open QCheck2
open Lwt.Syntax
open Arbitrary.Act

let session = Protocol.Session_id "s"
let sheets = [ "Devices"; "People" ]
let surfaces = [ "HomeWorkspace"; "Devices"; "People"; "Paint"; "Sketch"; "w1" ]

(** A core listening on a fresh project: its log and door, and the commands its handler was given. *)
type core = { log : Log.t; door : Team.Door.t; started : Listener.started; handled : Protocol.command list ref; owned : string list ref }

(** A page's socket to the core, as a browser holds it. *)
type socket = { input : Lwt_io.input_channel; output : Lwt_io.output_channel; fd : Lwt_unix.file_descr }

(** What a socket hears next. *)
type heard = Heard of Protocol.inbound | Closed | Silent

(** Who opens a socket: the owner by the launch token, or a guest by an invite's code. *)
type reader = Owner | Guest of Team.Invite.Scope.t

let started ?clips acts =
  let dir = Pbt.temp_dir "teaide-pbt-listener" in
  Unix.mkdir (Filename.concat dir "org") 0o700;
  let log = Result.get_ok (Log.open_ ~dir) in
  List.iter (fun act -> ignore (Log.append log ~session (body act))) acts;
  let door =
    Team.Door.create log ~session ~project:dir ~org:(Filename.concat dir "org")
      ~owner:{ handle = Team.Handle.of_name "Ravi Patel"; name = "Ravi Patel"; email = "ravi@example.invalid"; team = ""; title = ""; layer = None; github = None }
  in
  let display = Display.create () in
  List.iter (fun name -> ignore (Display.publish display (Widget_id name) (`String name))) ("Home" :: surfaces);
  let handled = ref [] and owned = ref [] in
  let commands : Listener.commands =
    {
      owned =
        (fun ~call ~integration:_ ~tool:_ ~arguments:_ ~reply ->
          owned := call :: !owned;
          reply (Tool_answered { call; result = `Null }));
      handle =
        (fun ~by:_ ~runs:_ ~reply command ->
          handled := command :: !handled;
          match command with Agent_stop { agent } -> reply (Problem { problem = Agent_not_running { agent } }) | _ -> Lwt.return_unit);
      watch = (fun ~sources:_ ~reply:_ -> Lwt.return_unit);
      display;
      reaches = (fun (Widget_id name) -> if List.mem name sheets then Withheld else Sent);
      layouts = Layout.Store.open_ log ~session ~owner:(Person_id "owner") ~dir;
      team =
        {
          door;
          judge = (fun _ _ -> Lwt.return_error Protocol.Owner_only);
          github = (fun _ ~token:_ -> Lwt.return_error Protocol.Owner_only);
          layers = (fun _ -> dir);
          surface = (fun _ asked -> asked);
          web = (fun ~origin:_ _ -> Lwt.return_none);
          veil = Team.Veil.create ~folder:dir;
        };
      standing = (fun () -> Trust.Trusted);
      folder = dir;
      host = (fun () -> "Ravi");
      trusted = (fun () -> Lwt.return_ok ());
      secret = (fun ~integration:_ ~variable:_ _ -> Lwt.return_error Protocol.Owner_only);
      use = (fun ~integration:_ _ -> Lwt.return_error Protocol.Owner_only);
      pages = [];
      relay = Relay.opened ~reach:(fun _ -> Lwt.return_error Protocol.Owner_only) ~ready:(fun _ -> Lwt.return_unit) ~connect:Relay.wire;
      mcp = { tools = (fun () -> Integration.Surface.of_integrations []); placed = (fun _ -> None); asked = (fun ~said:_ _ -> Lwt.return Listener.Declined); resources = [] };
    }
  in
  Lwt.map (fun started -> { log; door; started; handled; owned }) (Listener.start ~root:dir ~kept:(Filename.concat dir "kept") ~log ?clips commands)

let token core = function
  | Owner -> List.nth (String.split_on_char '=' core.started.url) 1
  | Guest scope ->
      let permit = Result.get_ok (Team.Permit.grant (Team.Door.owner core.door) Invite) in
      Result.fold ~ok:(fun (_, code) -> Team.Invite.Code.to_string code) ~error:(fun _ -> failwith "the invite is not minted")
        (Team.Door.invite core.door permit ~name:"Sam Okafor" ~role:Builder ~hours:1 ~scope ~audience:Anyone)

let opened ?(host = "127.0.0.1") ?origin core token =
  let port = int_of_string (List.nth (String.split_on_char ':' core.started.origin) 2) in
  let fd = Lwt_unix.socket Unix.PF_INET Unix.SOCK_STREAM 0 in
  Lwt_unix.setsockopt fd Unix.TCP_NODELAY true;
  let* () = Lwt_unix.connect fd (Unix.ADDR_INET (Unix.inet_addr_loopback, port)) in
  let socket = { input = Lwt_io.of_fd ~mode:Lwt_io.input fd; output = Lwt_io.of_fd ~mode:Lwt_io.output fd; fd } in
  let* () =
    Lwt_io.write socket.output
      (Printf.sprintf
         "GET /ws?token=%s HTTP/1.1\r\nHost: %s:%d\r\nOrigin: %s\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n\r\n"
         token host (port) (Option.value ~default:core.started.origin origin))
  in
  let* () = Lwt_io.flush socket.output in
  let* status = Lwt_io.read_line socket.input in
  let rec headers () = Lwt.bind (Lwt_io.read_line_opt socket.input) (function Some "" | Some "\r" | None -> Lwt.return_unit | Some _ -> headers ()) in
  let* () = headers () in
  Lwt.return (String.trim status, socket)

let closed socket = Lwt.catch (fun () -> Lwt_unix.close socket.fd) (fun _ -> Lwt.return_unit)

let send socket command =
  let text = Yojson.Safe.to_string (Protocol.command_to_json command) in
  let length = String.length text in
  let head =
    if length < 126 then Printf.sprintf "\x81%c" (Char.chr (0x80 lor length))
    else Printf.sprintf "\x81\xfe%c%c" (Char.chr (length lsr 8)) (Char.chr (length land 0xff))
  in
  Lwt.bind (Lwt_io.write socket.output (head ^ "\000\000\000\000" ^ text)) (fun () -> Lwt_io.flush socket.output)

let heard socket =
  let bytes length =
    let buffer = Bytes.create length in
    Lwt.map (fun () -> buffer) (Lwt_io.read_into_exactly socket.input buffer 0 length)
  in
  let rec frame () =
    let* head = bytes 2 in
    let* length =
      match Char.code (Bytes.get head 1) land 0x7f with
      | 126 -> Lwt.map (fun b -> Bytes.get_uint16_be b 0) (bytes 2)
      | 127 -> Lwt.map (fun b -> Int64.to_int (Bytes.get_int64_be b 0)) (bytes 8)
      | short -> Lwt.return short
    in
    let* payload = bytes length in
    match Char.code (Bytes.get head 0) land 0x0f with
    | 0x1 -> (
        let json = Yojson.Safe.from_string (Bytes.to_string payload) in
        match (Yojson.Safe.Util.member "event" json, Yojson.Safe.Util.member "reply" json) with
        | `Null, reply -> Lwt.return (Heard (Replied (Result.get_ok (Protocol.reply_parsed reply))))
        | event, _ -> Lwt.return (Heard (Logged (Result.get_ok (Protocol.event_parsed event)))))
    | 0x8 -> Lwt.return Closed
    | _ -> frame ()
  in
  Lwt.pick [ Lwt.catch frame (fun _ -> Lwt.return Closed); Lwt.map (fun () -> Silent) (Lwt_unix.sleep 5.) ]

let until socket ~last =
  let rec gathered kept =
    Lwt.bind (heard socket) (function
      | Heard inbound -> (
          match last inbound with Some final -> Lwt.return (Some (List.rev (inbound :: kept), final)) | None -> gathered (inbound :: kept))
      | Closed | Silent -> Lwt.return_none)
  in
  gathered []

let room key = Result.get_ok (Team.Room.of_key key)
let seqs events = List.map (fun (event : Protocol.event) -> event.seq) events

(** A core kept up for every case of one property, and each act its log holds with the act's seq, newest first. *)
type shared = { core : core; mutable acts : (int * Arbitrary.Act.t) list }

(** One case: the room key of the chat a guest is held to, and acts whose ids are the case's own. *)
type case = { key : string; acts : Arbitrary.Act.t list; prefix : string }

(** What a case wrote: the seq before it, its sentinel's seq, the seqs of the events its chat holds, and that chat. *)
type wrote = { before : int; last : int; ours : int list; chat : Arbitrary.Act.held }

let shared () = lazy { core = Lwt_main.run (started []); acts = [] }

let case =
  Gen.(
    int_bound 1_000_000_000 >>= fun n ->
    let prefix = "k" ^ string_of_int n ^ "_" in
    let named = List.map (fun id -> prefix ^ id) in
    map2
      (fun key acts -> { key; acts; prefix })
      (oneof_list [ "goal:" ^ prefix ^ "g1"; "goal:" ^ prefix ^ "g2@sqlgg"; "thread:" ^ prefix ^ "t1" ])
      (list_size (int_range 0 40) (gen ~goals:(named goals) ~threads:(named threads) ~files ~prefix)))

let print { key; acts; _ } = key ^ "\n" ^ String.concat "\n" (List.map (fun (event : Protocol.event) -> Yojson.Safe.to_string (Protocol.event_to_json event)) (events acts))

let written shared { key; acts; _ } =
  let sentinel =
    match String.split_on_char ':' (List.hd (String.split_on_char '@' key)) with
    | [ "goal"; goal ] -> Followed goal
    | _ -> Questioned { question = "u9"; thread = List.nth (String.split_on_char ':' key) 1 }
  in
  let before = Log.last shared.core.log in
  List.iter (fun act -> shared.acts <- ((Log.append shared.core.log ~session (body act)).seq, act) :: shared.acts) (acts @ [ sentinel ]);
  let all = Array.of_list (List.rev shared.acts) in
  let chat, kept = held key (Array.to_list (Array.map snd all)) in
  { before; last = Log.last shared.core.log; ours = List.filter (fun seq -> seq > before) (List.map (fun (event : Protocol.event) -> fst all.(event.seq)) kept); chat }

let window core { before; last; _ } = List.filter (fun (event : Protocol.event) -> event.seq <= last) (Log.since core.log before)

let seen ?from core reader wrote =
  let fed socket ~from { last; _ } =
    let* () = send socket (Log_since { seq = from }) in
    Lwt.map
      (Option.map (fun (inbound, _) -> List.filter_map (function Protocol.Logged (event : Protocol.event) -> Some event.seq | Replied _ -> None) inbound))
      (until socket ~last:(function Logged (event : Protocol.event) when event.seq = last -> Some () | Logged _ | Replied _ -> None))
  in
  let framed socket =
    let shown names =
      let* () = send socket (Display_attach { surfaces = List.map (fun name -> { Protocol.surface = Widget_id name; have = 0 }) names }) in
      Lwt_list.iter_s (fun name -> send socket (Surface_visibility { surface = Widget_id name; visibility = Shown })) names
    in
    let* () = shown surfaces in
    let* () = shown [ "Home" ] in
    Lwt.map
      (Option.map (fun (inbound, _) ->
           List.sort compare (List.filter_map (function Protocol.Replied (Display_frame { surface = Widget_id name; _ }) -> Some name | Replied _ | Logged _ -> None) inbound)))
      (until socket ~last:(function Replied (Display_frame { surface = Widget_id "Home"; _ }) -> Some () | Replied _ | Logged _ -> None))
  in
  Lwt_main.run
    (let* status, socket = opened core (token core reader) in
     let* feed = fed socket ~from:(Option.value ~default:wrote.before from) wrote in
     let* frames = framed socket in
     let* () = closed socket in
     Lwt.return (status, feed, frames))

let reads ~feed ~frames ~expected:(fed, framed) =
  (feed = fed || Test.fail_reportf "fed %s, not %s" (String.concat " " (List.map string_of_int feed)) (String.concat " " (List.map string_of_int fed)))
  && (frames = List.sort compare ("Home" :: framed) || Test.fail_reportf "framed %s" (String.concat " " frames))

let quiet status feed frames =
  Test.fail_reportf "the socket went quiet (%s): %s" status
    (match (feed, frames) with None, _ -> "no feed" | Some _, None -> "no frames" | Some _, Some _ -> "")

let owner_all =
  let shared = shared () in
  Test.make ~name:"the owner's socket gets every event of the log and the frames of every widget, their own sheets too" ~count:(Pbt.count 50) ~print case
    (fun case ->
      let shared = Lazy.force shared in
      let wrote = written shared case in
      let logged = window shared.core wrote in
      match seen shared.core Owner wrote with
      | _, Some feed, Some frames -> reads ~feed ~frames ~expected:(seqs (Log.settled logged), surfaces)
      | status, feed, frames -> quiet status feed frames)

let project_guest =
  let shared = shared () in
  let guest_sees (event : Protocol.event) =
    match event.body with
    | Device_paired _ | Device_asked _ | Device_declined _ | Device_revoked _ | Question_widget _ -> false
    | Widget_live { widget = Widget_id name; _ } | Consent_asked { asker = For_widget (Widget_id name); _ } -> not (List.mem name sheets)
    | _ -> true
  in
  Test.make ~name:"a guest of the whole project gets every event and widget frame but the owner's devices, own sheets and the widgets questions made"
    ~count:(Pbt.count 100) ~print case (fun case ->
      let shared = Lazy.force shared in
      let wrote = written shared case in
      let logged = window shared.core wrote in
      match seen shared.core (Guest Project) wrote with
      | _, Some feed, Some frames ->
          reads ~feed ~frames ~expected:(seqs (Log.settled (List.filter guest_sees logged)), List.filter (fun name -> not (List.mem name sheets)) surfaces)
      | status, feed, frames -> quiet status feed frames)

let chat_guest =
  let shared = shared () in
  Test.make
    ~name:"a guest held to one chat gets exactly her chat's events, and the frames of her desktop and of the widgets made in her chat, never the owner's sheets"
    ~count:(Pbt.count 200) ~print case (fun case ->
      let shared = Lazy.force shared in
      let wrote = written shared case in
      let logged = window shared.core wrote in
      match seen shared.core (Guest (Chat (room case.key))) wrote with
      | _, Some feed, Some frames ->
          reads ~feed ~frames
            ~expected:
              ( seqs (Log.settled (List.filter (fun (event : Protocol.event) -> List.mem event.seq wrote.ours) logged)),
                List.filter (fun name -> (List.mem name desks || List.mem ("widget:" ^ name) wrote.chat.ids) && not (List.mem name sheets)) surfaces )
      | status, feed, frames -> quiet status feed frames)

let returning =
  let shared = shared () in
  Test.make ~name:"a guest held to one chat who picks the log up part way, as her page does after a reconnect, gets exactly her chat's events after that point"
    ~count:(Pbt.count 100)
    ~print:(fun (case, cut) -> Printf.sprintf "from %d of\n%s" cut (print case))
    Gen.(pair case (int_range 0 40))
    (fun (case, cut) ->
      let shared = Lazy.force shared in
      let wrote = written shared case in
      let from = wrote.before + min cut (List.length case.acts) in
      let logged = List.filter (fun (event : Protocol.event) -> event.seq > from) (window shared.core wrote) in
      match seen ~from shared.core (Guest (Chat (room case.key))) wrote with
      | _, Some feed, Some frames ->
          reads ~feed ~frames
            ~expected:
              ( seqs (Log.settled (List.filter (fun (event : Protocol.event) -> List.mem event.seq wrote.ours) logged)),
                List.filter (fun name -> (List.mem name desks || List.mem ("widget:" ^ name) wrote.chat.ids) && not (List.mem name sheets)) surfaces )
      | status, feed, frames -> quiet status feed frames)

let stops =
  let shared = shared () in
  Test.make
    ~name:"an agent.stop reaches the core from the owner and a builder of the project always, and from a builder held to one chat exactly when the agent is her chat's"
    ~count:(Pbt.count 100) ~print case (fun case ->
      let shared = Lazy.force shared in
      let wrote = written shared case in
      shared.core.handled := [];
      let agents = List.init 6 (fun n -> case.prefix ^ "a" ^ string_of_int (n + 1)) in
      let answers reader =
        Lwt_main.run
          (let* _, socket = opened shared.core (token shared.core reader) in
           let* answered =
             Lwt_list.map_s
               (fun agent ->
                 let* () = send socket (Agent_stop { agent = Agent_id agent }) in
                 Lwt.map (Option.map snd) (until socket ~last:(function Replied (Problem { problem }) -> Some problem | Replied _ | Logged _ -> None)))
               agents
           in
           let* () = closed socket in
           Lwt.return answered)
      in
      let reached answers = List.filter_map (fun (agent, answer) -> match answer with Some (Protocol.Agent_not_running _) -> Some agent | Some _ | None -> None) (List.combine agents answers) in
      let refused answers = List.for_all (function Some (Protocol.Agent_not_running _ | Outside_chat _) -> true | Some _ | None -> false) answers in
      let owner = answers Owner and whole = answers (Guest Project) and one = answers (Guest (Chat (room case.key))) in
      reached owner = agents && reached whole = agents && refused one
      && reached one = List.filter (fun agent -> List.mem ("agent:" ^ agent) wrote.chat.ids) agents
      && List.length !(shared.core.handled) = (2 * List.length agents) + List.length (reached one))

let owners_own =
  let shared = shared () in
  Test.make
    ~name:"a tool call reaches the owner's own path only from the owner's socket; a guest's, of the project or of one chat, goes the ordinary way"
    ~count:(Pbt.count 50)
    Gen.(pair (list_size (int_range 1 4) (string_size ~gen:(char_range 'a' 'z') (int_range 1 8))) (oneof_list [ "machines"; "node"; "files"; "terminal" ]))
    (fun (tools, integration) ->
      let shared = Lazy.force shared in
      let calls reader =
        shared.core.handled := [];
        shared.core.owned := [];
        Lwt_main.run
          (let* _, socket = opened shared.core (token shared.core reader) in
           let* () =
             Lwt_list.iteri_s (fun at tool -> send socket (Tool_call { call = Printf.sprintf "c%d" at; integration; tool; arguments = `Assoc [] })) tools
           in
           let* () = Lwt_unix.sleep 0.2 in
           let* () = closed socket in
           Lwt.return
             ( List.sort compare !(shared.core.owned),
               List.filter_map (function Protocol.Tool_call { call; _ } -> Some call | _ -> None) !(shared.core.handled) ))
      in
      let ids = List.sort compare (List.mapi (fun at _ -> Printf.sprintf "c%d" at) tools) in
      let owner_owned, owner_handled = calls Owner and guest_owned, _ = calls (Guest Project) and held_owned, _ = calls (Guest (Chat (room "goal:g1"))) in
      (owner_owned = ids || Test.fail_reportf "the owner's calls went %s" (String.concat " " owner_owned))
      && (owner_handled = [] || Test.fail_report "an owner's call went the ordinary way")
      && (guest_owned = [] || Test.fail_report "a guest's call went the owner's own way")
      && (held_owned = [] || Test.fail_report "a held guest's call went the owner's own way"))

let whole =
  Test.make ~name:"a page that asks for the log again while an answer is still on its way gets every message whole, then the log to its end" ~count:(Pbt.count 8)
    ~print:Print.(pair int (list int))
    Gen.(pair (int_range 20 40) (list_size (int_range 1 6) (int_range 0 30)))
    (fun (events, pauses) ->
      Lwt_main.run
        (let* core = started [] in
         List.iter
           (fun at ->
             ignore
               (Log.append core.log ~session
                  (Question_answered { question = Question_id (string_of_int at); answer = String.make 120_000 'x' ^ "я"; sources = []; tokens = 1; cost_usd = None })))
           (List.init events Fun.id);
         let* _, socket = opened core (token core Owner) in
         let* () =
           Lwt_list.iter_s (fun pause -> Lwt.bind (send socket (Log_since { seq = 0 })) (fun () -> Lwt_unix.sleep (float_of_int pause /. 1000.))) pauses
         in
         let* () = send socket (Log_since { seq = 0 }) in
         let* () = Lwt_unix.sleep 0.05 in
         let asked = 1 + List.length pauses in
         let rec read seen =
           Lwt.bind (heard socket) (function
             | Heard (Logged event) when event.seq = Log.last core.log -> Lwt.return (List.rev (event.seq :: seen))
             | Heard (Logged event) -> read (event.seq :: seen)
             | Heard (Replied _) -> read seen
             | Closed | Silent -> Lwt.return (List.rev seen))
         in
         let* seen = read [] in
         let* () = closed socket in
         let wanted = List.map (fun (event : Protocol.event) -> event.seq) (Log.since core.log 0) in
         let tail = List.filteri (fun at _ -> at >= List.length seen - List.length wanted) seen in
         Lwt.return (tail = wanted || Test.fail_reportf "asked %d times, read %d messages, the last run is not the log" asked (List.length seen))))

let unit name check = Test.make ~name ~count:1 (Gen.pure ()) (fun () -> Lwt_main.run (check ()))

let units =
  let fresh () = started [ Started "g1"; Spawned { agent = "a1"; goal = "g1"; parent = None } ] in
  [
    unit "a socket with a token the core never gave is refused" (fun () ->
        let* core = fresh () in
        let* status, socket = opened core "0123456789abcdef" in
        let* () = closed socket in
        Lwt.return (String.ends_with ~suffix:"403 Forbidden" status || Test.fail_reportf "answered %s" status));
    unit "a socket opened from another site is refused, even with the owner's token" (fun () ->
        let* core = fresh () in
        let* status, socket = opened ~origin:"https://evil.example" core (token core Owner) in
        let* () = closed socket in
        Lwt.return (String.ends_with ~suffix:"403 Forbidden" status || Test.fail_reportf "answered %s" status));
    unit "a request for a host the core is not is misdirected" (fun () ->
        let* core = fresh () in
        let* status, socket = opened ~host:"rebound.example" core (token core Owner) in
        let* () = closed socket in
        Lwt.return (String.ends_with ~suffix:"421 Misdirected Request" status || Test.fail_reportf "answered %s" status));
    unit "a revoked invite's socket is told its admission ended, and hears nothing else" (fun () ->
        let* core = fresh () in
        let code = token core (Guest Project) in
        let invite = List.hd (String.split_on_char '.' code) in
        ignore (Team.Door.revoke core.door (Result.get_ok (Team.Permit.grant (Team.Door.owner core.door) Invite)) invite);
        let* status, socket = opened core code in
        let* first = heard socket in
        let* second = heard socket in
        let* () = closed socket in
        Lwt.return
          (String.ends_with ~suffix:"101 Switching Protocols" status
          && (match (first, second) with Heard (Replied (Problem { problem = Admission_ended })), Closed -> true | _ -> false)));
    unit "a guest held to one chat is greeted with the chat she was invited to, by its title" (fun () ->
        let* core = fresh () in
        let* _, socket = opened core (token core (Guest (Chat (room "goal:g1")))) in
        let* first = heard socket in
        let* () = closed socket in
        Lwt.return
          (match first with
          | Heard (Replied (Member_admitted { invitation = Some { chat = Some { title; _ }; _ }; role; _ })) -> title = "Fix g1" && role = Role_builder
          | _ -> false));
    unit "a held guest's socket never hears of another chat's agents, even when they act after she came in" (fun () ->
        let* core = fresh () in
        let* _, socket = opened core (token core (Guest (Chat (room "goal:g1")))) in
        let* () = send socket (Log_since { seq = 0 }) in
        List.iter
          (fun act -> ignore (Log.append core.log ~session (body act)))
          [ Started "g2"; Spawned { agent = "a2"; goal = "g2"; parent = None }; Stepped "a2"; Stepped "a1"; Followed "g1" ];
        let* fed = until socket ~last:(function Logged { body = Goal_followed _; seq; _ } -> Some seq | Logged _ | Replied _ -> None) in
        let* () = closed socket in
        Lwt.return
          (match fed with
          | Some (inbound, _) ->
              List.filter_map (function Protocol.Logged (event : Protocol.event) -> Some event.body | Replied _ -> None) inbound
              = List.map body [ Started "g1"; Spawned { agent = "a1"; goal = "g1"; parent = None }; Stepped "a1"; Followed "g1" ]
          | None -> false));
  ]

let media_sides =
  let core =
    lazy
      (Lwt_main.run
         (started ~clips:{ capture = (fun ~take:_ _ -> None); play = (fun ~path:_ ~key:_ -> Error `Forbidden); remote = Clips.Remote.opened } []))
  in
  let answered fd path =
    let input = Lwt_io.of_fd ~mode:Lwt_io.input fd and output = Lwt_io.of_fd ~mode:Lwt_io.output fd in
    let* () = Lwt_io.write output (Printf.sprintf "GET %s HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n" path) in
    let* () = Lwt_io.flush output in
    let* status = Lwt_io.read_line input in
    let rec headers kept =
      Lwt.bind (Lwt_io.read_line_opt input) (function
        | Some "" | Some "\r" | None -> Lwt.return (List.rev kept)
        | Some line -> headers (Option.fold ~none:kept ~some:(fun at -> (String.lowercase_ascii (String.sub line 0 at), String.trim (String.sub line (at + 1) (String.length line - at - 1))) :: kept) (String.index_opt line ':')))
    in
    let* headers = headers [] in
    let* body = Lwt_io.read ~count:(Option.fold ~none:0 ~some:int_of_string (List.assoc_opt "content-length" headers)) input in
    Lwt.return (String.trim status, List.assoc_opt "location" headers, body)
  in
  Test.make ~name:"a widget's signed media address sends the Mac's own screen on to the URL, and tells a guest or a phone through the cloud the URL in words"
    ~count:(Pbt.count 30)
    Gen.(pair (oneof_list [ "http"; "https" ]) (string_size ~gen:(oneof_list [ 'a'; 'z'; '0'; '-'; '.'; '/'; '_' ]) (int_range 1 30)))
    (fun (scheme, rest) ->
      let core = Lazy.force core in
      let url = scheme ^ "://example.com/" ^ rest in
      let path = "/" ^ Clips.Remote.address (Widget_id "Player") (Result.get_ok (Clips.Remote.granted ~hosts:[ "example.com" ] url)) in
      let local, through =
        Lwt_main.run
          (let port = int_of_string (List.nth (String.split_on_char ':' core.started.origin) 2) in
           let fd = Lwt_unix.socket Unix.PF_INET Unix.SOCK_STREAM 0 in
           let* () = Lwt_unix.connect fd (Unix.ADDR_INET (Unix.inet_addr_loopback, port)) in
           let* local = answered fd path in
           let* () = Lwt_unix.close fd in
           let ours, theirs = Lwt_unix.socketpair Unix.PF_UNIX Unix.SOCK_STREAM 0 in
           Lwt.async (fun () -> core.started.invited "door" theirs);
           let* through = answered ours path in
           let* () = Lwt_unix.close ours in
           Lwt.return (local, through))
      in
      match (local, through) with
      | (found, Some location, _), (fine, None, said) ->
          (String.ends_with ~suffix:"302 Found" found && String.equal location url && String.ends_with ~suffix:"200 OK" fine && String.equal said url)
          || Test.fail_reportf "%s %s; %s %s" found location fine said
      | (found, _, _), (fine, _, said) -> Test.fail_reportf "%s; %s %s" found fine said)

let () = Pbt.run (units @ [ owner_all; project_guest; chat_guest; returning; stops; owners_own; media_sides; whole ])
