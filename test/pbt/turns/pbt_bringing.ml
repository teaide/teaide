(* A guest's own agent works in a room over a link that breaks at any moment and comes back. Every message is a turn that
   ends, every question to her is settled, and the agent she brought again answers. *)
open QCheck2
open Lwt.Syntax

(** What her agent does with a message. *)
type does =
  | Replies
  | Runs of [ `Yes | `No | `Always ]  (** Asks her to run a command, which she answers on her own terminal, and replies. *)
  | Runs_unanswered  (** Asks her, and her link breaks before she answers. *)
  | Vanishes  (** Her link breaks before it replies. *)
[@@deriving show { with_path = false }]

(** How her link breaks: the room's core hears of it at once, or only once her next link is up. *)
type breaks = Closes | Goes_silent [@@deriving show { with_path = false }]

type message = { does : does; breaks : breaks; sender : [ `Owner | `Host ] } [@@deriving show { with_path = false }]

type wire = { carrier : Cloud.Tunnel.carrier; ended : unit -> unit }

let host : Protocol.steerer = { person = "ravi-patel"; name = "Ravi Patel" }
let conversation = Protocol.Conversation_id "01J00000000000000000000000"

let crossed () =
  let one, to_one = Lwt_stream.create () and other, to_other = Lwt_stream.create () in
  let phase = ref `Open in
  let ended () =
    if !phase <> `Closed then (
      phase := `Closed;
      to_one None;
      to_other None)
  in
  let side mine theirs =
    let send text =
      match !phase with
      | `Open ->
          theirs (Some text);
          Lwt.return_unit
      | `Silent -> Lwt.return_unit
      | `Closed -> Lwt.fail (Unix.Unix_error (EPIPE, "write", ""))
    in
    let close () =
      if !phase = `Open then ended ();
      Lwt.return_unit
    in
    { carrier = { Cloud.Tunnel.send; receive = (fun () -> Lwt_stream.get mine); close }; ended }
  in
  (side one to_other, side other to_one, fun () -> phase := `Silent)

let holds messages =
  let dir = Chat_world.project () in
  let world = Chat_world.started dir in
  let session = Chat_world.session in
  let rooms =
    Rooms.create world.log ~session ~agents:world.agents ~project:dir ~words:(Converse.spoken world.converse) ~sight:(fun _ -> Lanes.Catchup.Every_chat)
  in
  Result.iter_error (fun _ -> failwith "host") (Rooms.host rooms world.hub);
  let door =
    Team.Door.create world.log ~session ~project:dir ~org:(Filename.concat dir "org")
      ~owner:{ handle = Team.Handle.of_name host.name; name = host.name; email = "ravi@example.invalid"; team = ""; title = ""; layer = None; github = None }
  in
  let permit = Result.get_ok (Team.Permit.grant (Team.Door.owner door) Invite) in
  let invite, code = Result.get_ok (Team.Door.invite door permit ~name:"Asya" ~role:Approver ~hours:1 ~scope:Project ~audience:Anyone) in
  let owner : Protocol.steerer = { person = Team.Handle.to_string invite.handle; name = invite.name } in
  let chat () = Lwt.return_ok { Rooms.checkout = dir; title = "Fix it"; owner = host; agent = None } in
  let bringing =
    Bringing.Host.create world.log ~session ~rooms ~agents:world.agents ~door ~veil:(Team.Veil.create ~folder:dir) ~chat:(fun _ -> chat)
  in
  let ok problem = Result.fold ~ok:Fun.id ~error:(fun problem -> failwith (Protocol.problem_name problem)) problem in
  ok
    (Bringing.Host.rule bringing ~by:host conversation
       (Bring_own { rules = { running = Running_asks_its_owner; project_skills = Project_skills_off; own_skills = Own_skills_not_here; cap = None } }));
  let terms : Protocol.brought_terms = { sight = Sight_every_chat; requests = Requests_allowed; skills = Skills_off; spend = 1000; joining = None } in
  let bodies () = List.map (fun (event : Protocol.event) -> event.body) (Log.since world.log 0) in
  let ended () = List.length (List.filter (function Protocol.Room_turn_ended _ -> true | _ -> false) (bodies ())) in
  let within what promise =
    Duration.timeout (Duration.of_seconds 5.) ~late:() (Lwt.map ignore (Lwt.protected promise)) |> fun waited ->
    let* () = waited in
    match Lwt.state promise with Return value -> Lwt.return value | Sleep -> Test.fail_reportf "%s never came" what | Fail error -> Lwt.fail error
  in
  let gone = ref [] in
  let linked () =
    let hers, theirs, silent = crossed () in
    Lwt.async (fun () -> Lwt.catch (fun () -> Bringing.Host.linked bringing theirs.carrier) (fun _ -> Lwt.return_unit));
    let invite, key = Team.Invite.link_key code in
    let* opened = Bringing.Link.opened ~invite ~key hers.carrier in
    let link = match opened with Ok link -> link | Error (`Link error) -> failwith (Bringing.Link.describe error) in
    let up message = Bringing.Link.send link (Yojson.Basic.to_string (Brought.Wire.up_to_json message)) in
    let broken = function
      | Closes ->
          hers.ended ();
          Lwt.return_unit
      | Goes_silent ->
          silent ();
          gone := hers.ended :: !gone;
          Lwt.return_unit
    in
    let doing = ref None in
    let taken turn text =
      let at = List.find (fun at -> String.ends_with ~suffix:(Printf.sprintf "w%d" at) text) (List.init (List.length messages + 1) Fun.id) in
      match List.nth_opt messages at with
      | None | Some { does = Replies; _ } -> up (Replied { turn; text = Printf.sprintf "Did w%d" at })
      | Some { does = Vanishes; breaks; _ } -> broken breaks
      | Some ({ does = Runs _ | Runs_unanswered; _ } as message) ->
          doing := Some (turn, at, message);
          let params = `Assoc [ ("name", `String "lane__run"); ("arguments", `Assoc [ ("command", `String "true") ]) ] in
          up (Mcp { call = turn; message = Foreign (Json_rpc.to_json Versioned (Json_rpc.request ~id:turn ~params "tools/call")) })
    in
    let granted, grant = Lwt.wait () in
    let rec served () =
      let* frame = Bringing.Link.receive link in
      match Option.map (Derived.parsed Brought.Wire.down_of_json) frame with
      | None -> Lwt.return_unit
      | Some (Error _) -> served ()
      | Some (Ok down) ->
          let* () =
            match (down, !doing) with
            | Bring_asked { runtime; terms }, _ -> up (Brought { runtime; model = "m"; terms; shared = [] })
            | Granted _, _ ->
                Lwt.wakeup_later grant ();
                Lwt.return_unit
            | Turn { turn; text }, _ -> taken turn text
            | Owner_asked { ask; _ }, Some (_, _, { does = Runs answer; _ }) ->
                up (Owner_answered { ask; answer = (match answer with `Yes -> Yes | `No -> No | `Always -> Always) })
            | (Owner_asked _ | Mcp_answer _), Some (_, _, { does = Runs_unanswered; breaks; _ }) -> broken breaks
            | Mcp_answer _, Some (turn, at, _) -> up (Replied { turn; text = Printf.sprintf "Did w%d" at })
            | (Welcome _ | Owner_asked _ | Mcp_answer _ | Pause_asked _ | Take_back_asked | Stopped _), _ -> Lwt.return_unit
          in
          served ()
    in
    Lwt.async (fun () -> Lwt.catch served (fun _ -> Lwt.return_unit));
    let* () =
      up
        (Offer
           {
             device = "laptop";
             author = owner.name;
             email = "asya@example.invalid";
             offers = [ { runtime = Runtime_codex; backing = Backing_api_key; skills = []; instructions = None } ];
           })
    in
    let rec offered () =
      match Bringing.Host.offers bringing ~by:owner conversation with
      | Room_offered { offers = _ :: _; _ } -> Lwt.return_unit
      | _ -> Lwt.bind (Duration.sleep (Duration.of_ms 2)) offered
    in
    let* () = within "her offer" (offered ()) in
    let* brought = within "her agent" (Bringing.Host.bring bringing ~by:owner conversation Runtime_codex terms) in
    ok brought;
    let+ () = within "her lane" granted in
    List.iter (fun ended -> ended ()) !gone;
    gone := []
  in
  let key () = (List.hd (Option.get (Rooms.found rooms conversation)).agents).key in
  let spoken at { does; sender; _ } =
    let before = ended () in
    let by = match sender with `Owner -> owner | `Host -> host in
    let* () =
      match Rooms.heard rooms ~by ~chat ~said:(fun () -> Lwt.return_ok ()) ~addressed:(Some (key ())) conversation (Printf.sprintf "w%d" at) with
      | Taken taking -> Lwt.map ok taking
      | Not_a_room -> failwith "not a room"
    in
    let* () = match does with Replies | Runs _ -> Lwt.return_unit | Runs_unanswered | Vanishes -> Lwt.bind (Duration.sleep (Duration.of_ms 60)) linked in
    let rec over () = match ended () > before with true -> Lwt.return_unit | false -> Lwt.bind (Duration.sleep (Duration.of_ms 5)) over in
    let+ () = within (Printf.sprintf "the end of w%d (%s)" at (show_does does)) (over ()) in
    let answered = List.exists (function Protocol.Room_spoke { text; _ } -> text = Printf.sprintf "Did w%d" at | _ -> false) (bodies ()) in
    match (does, answered) with
    | (Replies | Runs _), false -> Test.fail_reportf "w%d (%s) was not answered" at (show_does does)
    | (Runs_unanswered | Vanishes), true -> Test.fail_reportf "w%d was answered by nobody" at
    | (Replies | Runs _), true | (Runs_unanswered | Vanishes), false -> ()
  in
  Lwt_main.run
    (let* () = linked () in
     Lwt_list.iteri_s spoken (messages @ [ { does = Replies; breaks = Closes; sender = `Owner } ]));
  let count f = List.length (List.filter f (bodies ())) in
  let asked = count (function Protocol.Room_owner_asked _ -> true | _ -> false) and settled = count (function Protocol.Room_owner_answered _ -> true | _ -> false) in
  asked = settled || Test.fail_reportf "she was asked %d times and %d are settled" asked settled

let () =
  Lwt.async_exception_hook := ignore;
  let message =
    Gen.(
      map3
        (fun does breaks sender -> { does; breaks; sender })
        (oneof_weighted
           [ (2, pure Replies); (3, map (fun answer -> Runs answer) (oneof_list [ `Yes; `No; `Always ])); (2, pure Runs_unanswered); (2, pure Vanishes) ])
        (oneof_list [ Closes; Goes_silent ])
        (oneof_list [ `Owner; `Host ]))
  in
  Pbt.run
    [
      Test.make ~name:"every message to a guest's agent is a turn that ends, wherever her link breaks, and she can bring it again" ~count:(Pbt.count 12)
        ~print:Print.(list show_message)
        Gen.(list_size (int_range 0 5) message)
        holds;
    ]
