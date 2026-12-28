(* A guest's own agent works in a room over a link that breaks at any moment and comes back, and may be sent away or taken to
   another chat while it works. Every message is a turn that ends, nobody is asked anything on behalf of a turn that is
   over, and the agent she brought again answers. *)
open QCheck2
open Lwt.Syntax

(** What her agent does with a message. *)
type does =
  | Replies
  | Runs of [ `Yes | `No | `Always ]  (** Asks to run a command, which is answered, and replies. *)
  | Runs_unanswered  (** Asks, and her link breaks before anybody answers. *)
  | Vanishes  (** Her link breaks before it replies. *)
  | Replies_asking  (** Asks to run a command and replies without waiting for the answer. *)
  | Sent_away of [ `Asking | `Thinking ]  (** The room's owner removes it while it works. *)
  | Taken_elsewhere of [ `Asking | `Thinking ]  (** She brings it to another chat while it works here. *)
[@@deriving show { with_path = false }]

(** How her link breaks: the room's core hears of it at once, or only once her next link is up. *)
type breaks = Closes | Goes_silent [@@deriving show { with_path = false }]

type message = { does : does; breaks : breaks; sender : [ `Owner | `Host ] } [@@deriving show { with_path = false }]

(** Who lets her agent run a command. *)
type rule = Asks_its_owner | Asks_the_host [@@deriving show { with_path = false }]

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

let other = Protocol.Conversation_id "01J00000000000000000000001"

let holds (rule, messages) =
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
  List.iter (fun conversation ->
  ok
    (Bringing.Host.rule bringing ~by:host conversation
       (Bring_own { rules = { running = (match rule with Asks_its_owner -> Running_asks_its_owner | Asks_the_host -> Running_asks_me); project_skills = Project_skills_off; own_skills = Own_skills_not_here; cap = None } }))) [ conversation; other ];
  let terms : Protocol.brought_terms = { sight = Sight_every_chat; requests = Requests_allowed; skills = Skills_off; spend = 1000; joining = None } in
  let bodies () = List.map (fun (event : Protocol.event) -> event.body) (Log.since world.log 0) in
  let ended () = List.length (List.filter (function Protocol.Room_turn_ended _ -> true | _ -> false) (bodies ())) in
  let within what promise =
    Duration.timeout (Duration.of_seconds 5.) ~late:() (Lwt.map ignore (Lwt.protected promise)) |> fun waited ->
    let* () = waited in
    match Lwt.state promise with Return value -> Lwt.return value | Sleep -> Test.fail_reportf "%s never came" what | Fail error -> Lwt.fail error
  in
  let gone = ref [] in
  let grants = ref 0 and called = ref `Waits and under_way = ref None in
  let up = ref (fun (_ : Brought.Wire.up) -> Lwt.return_unit) and broken = ref (fun (_ : breaks) -> Lwt.return_unit) in
  let open_questions () =
    let all = bodies () in
    let consents = List.filter_map (function Protocol.Consent_answered { consent; _ } -> Some consent | _ -> None) all in
    let settled = List.filter_map (function Protocol.Room_owner_answered { agent; ask; _ } -> Some (agent, ask) | _ -> None) all in
    let asked = List.filter_map (function Protocol.Room_owner_asked { agent; ask; _ } -> Some (agent, ask) | _ -> None) all in
    let times known list = List.length (List.filter (( = ) known) list) in
    ( List.filter_map (function Protocol.Consent_asked { consent; _ } when not (List.mem consent consents) -> Some consent | _ -> None) all,
      List.filter (fun known -> times known asked > times known settled) (List.sort_uniq compare asked) )
  in
  let rec until what = match what () with true -> Lwt.return_unit | false -> Lwt.bind (Duration.sleep (Duration.of_ms 2)) (fun () -> until what) in
  let bring_to conversation =
    let before = !grants in
    let* brought = within "her agent" (Bringing.Host.bring bringing ~by:owner conversation Runtime_codex terms) in
    ok brought;
    within "her lane" (until (fun () -> !grants > before))
  in
  let linked () =
    let hers, theirs, silent = crossed () in
    Lwt.async (fun () -> Lwt.catch (fun () -> Bringing.Host.linked bringing theirs.carrier) (fun _ -> Lwt.return_unit));
    let invite, key = Team.Invite.link_key code in
    let* opened = Bringing.Link.opened ~invite ~key hers.carrier in
    let link = match opened with Ok link -> link | Error (`Link error) -> failwith (Bringing.Link.describe error) in
    up := (fun message -> Bringing.Link.send link (Yojson.Basic.to_string (Brought.Wire.up_to_json message)));
    broken := (function
      | Closes ->
          hers.ended ();
          Lwt.return_unit
      | Goes_silent ->
          silent ();
          gone := hers.ended :: !gone;
          Lwt.return_unit);
    let taken turn text =
      let at = List.find (fun at -> String.ends_with ~suffix:(Printf.sprintf "w%d" at) text) (List.init (List.length messages + 1) Fun.id) in
      called := `Waits;
      under_way := Some (turn, at);
      match List.nth_opt messages at with
      | None | Some { does = Replies; _ } -> !up (Replied { turn; text = Printf.sprintf "Did w%d" at })
      | Some { does = Vanishes; breaks; _ } -> !broken breaks
      | Some { does = Sent_away `Thinking | Taken_elsewhere `Thinking; _ } -> Lwt.return_unit
      | Some { does = Runs _ | Runs_unanswered | Replies_asking | Sent_away `Asking | Taken_elsewhere `Asking; _ } ->
          let params = `Assoc [ ("name", `String "lane__run"); ("arguments", `Assoc [ ("command", `String "true") ]) ] in
          !up (Mcp { call = turn; message = Foreign (Json_rpc.to_json Versioned (Json_rpc.request ~id:turn ~params "tools/call")) })
    in
    let rec served () =
      let* frame = Bringing.Link.receive link in
      match Option.map (Derived.parsed Brought.Wire.down_of_json) frame with
      | None -> Lwt.return_unit
      | Some (Error _) -> served ()
      | Some (Ok down) ->
          let* () =
            let does = Option.bind !under_way (fun (turn, at) -> Option.map (fun { does; _ } -> (turn, at, does)) (List.nth_opt messages at)) in
            match (down, does) with
            | Bring_asked { runtime; terms }, _ -> !up (Brought { runtime; model = "m"; terms; shared = [] })
            | Granted _, _ ->
                incr grants;
                Lwt.return_unit
            | Turn { turn; text }, _ -> taken turn text
            | Owner_asked { ask; _ }, Some (_, _, Runs answer) ->
                !up (Owner_answered { ask; answer = (match answer with `Yes -> Yes | `No -> No | `Always -> Always) })
            | Mcp_answer { call; _ }, Some (turn, at, does) when call = turn -> (
                called := `Answered;
                match does with
                | Runs _ -> !up (Replied { turn; text = Printf.sprintf "Did w%d" at })
                | Replies | Runs_unanswered | Vanishes | Replies_asking | Sent_away _ | Taken_elsewhere _ -> Lwt.return_unit)
            | (Welcome _ | Owner_asked _ | Mcp_answer _ | Pause_asked _ | Take_back_asked | Stopped _ | Turn_over _ | Ask_over _), _ -> Lwt.return_unit
          in
          served ()
    in
    Lwt.async (fun () -> Lwt.catch served (fun _ -> Lwt.return_unit));
    let* () =
      !up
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
    let+ () = bring_to conversation in
    List.iter (fun ended -> ended ()) !gone;
    gone := []
  in
  let key () = (List.find (fun (agent : Protocol.room_agent) -> Option.is_some agent.host) (Option.get (Rooms.found rooms conversation)).agents).key in
  let asks () = within "a question" (until (fun () -> !called = `Answered || open_questions () <> ([], []))) in
  let spoken at { does; sender; breaks } =
    let before = ended () in
    under_way := None;
    let by = match sender with `Owner -> owner | `Host -> host in
    let* () =
      match Rooms.heard rooms ~by ~chat ~said:(fun () -> Lwt.return_ok ()) ~addressed:(Some (key ())) conversation (Printf.sprintf "w%d" at) with
      | Taken taking -> Lwt.map ok taking
      | Not_a_room -> failwith "not a room"
    in
    let* () = within "the turn" (until (fun () -> Option.is_some !under_way || ended () > before)) in
    let began = function `Asking -> asks () | `Thinking -> Lwt.return_unit in
    let* () =
      match (does, rule) with
      | Replies, _ | Runs _, Asks_its_owner -> Lwt.return_unit
      | Runs answer, Asks_the_host ->
          let+ () = asks () in
          let grant = match answer with `Yes -> Protocol.Once | `No -> Deny | `Always -> Always in
          List.iter (fun consent -> ignore (Log.append world.log ~session (Consent_answered { consent; grant; by = Some host }))) (fst (open_questions ()))
      | Vanishes, _ -> Lwt.bind (Duration.sleep (Duration.of_ms 60)) linked
      | Runs_unanswered, _ ->
          let* () = asks () in
          let* () = !broken breaks in
          Lwt.bind (Duration.sleep (Duration.of_ms 60)) linked
      | Replies_asking, _ ->
          let* () = asks () in
          let turn, _ = Option.get !under_way in
          !up (Replied { turn; text = Printf.sprintf "Did w%d" at })
      | Sent_away stage, _ ->
          let* () = began stage in
          let* removed = Bringing.Host.remove bringing ~by:host conversation ~agent:(key ()) in
          ok removed;
          bring_to conversation
      | Taken_elsewhere stage, _ ->
          let* () = began stage in
          let* () = bring_to other in
          bring_to conversation
    in
    let rec over () = match ended () > before with true -> Lwt.return_unit | false -> Lwt.bind (Duration.sleep (Duration.of_ms 5)) over in
    let* () = within (Printf.sprintf "the end of w%d (%s)" at (show_does does)) (over ()) in
    let answered = List.exists (function Protocol.Room_spoke { text; _ } -> text = Printf.sprintf "Did w%d" at | _ -> false) (bodies ()) in
    let+ () = Duration.sleep (Duration.of_ms 5) in
    if open_questions () <> ([], []) then Test.fail_reportf "w%d (%s) is over and somebody is still asked for it" at (show_does does);
    match (does, answered) with
    | (Replies | Runs _ | Replies_asking), false -> Test.fail_reportf "w%d (%s) was not answered" at (show_does does)
    | (Runs_unanswered | Vanishes | Sent_away _ | Taken_elsewhere _), true -> Test.fail_reportf "w%d was answered by nobody" at
    | (Replies | Runs _ | Replies_asking), true | (Runs_unanswered | Vanishes | Sent_away _ | Taken_elsewhere _), false -> ()
  in
  Lwt_main.run
    (let* () = linked () in
     Lwt_list.iteri_s spoken (messages @ [ { does = Replies; breaks = Closes; sender = `Owner } ]));
  true

let () =
  Lwt.async_exception_hook := ignore;
  let message =
    Gen.(
      map3
        (fun does breaks sender -> { does; breaks; sender })
        (oneof_weighted
           [ (2, pure Replies); (3, map (fun answer -> Runs answer) (oneof_list [ `Yes; `No; `Always ])); (2, pure Runs_unanswered); (2, pure Vanishes); (2, pure Replies_asking);
             (2, map (fun stage -> Sent_away stage) (oneof_list [ `Asking; `Thinking ])); (2, map (fun stage -> Taken_elsewhere stage) (oneof_list [ `Asking; `Thinking ])) ])
        (oneof_list [ Closes; Goes_silent ])
        (oneof_list [ `Owner; `Host ]))
  in
  Pbt.run
    [
      Test.make ~name:"every message to a guest's agent is a turn that ends, wherever her link breaks, and she can bring it again" ~count:(Pbt.count 12)
        ~print:Print.(pair show_rule (list show_message))
        Gen.(pair (oneof_list [ Asks_its_owner; Asks_the_host ]) (list_size (int_range 0 5) message))
        holds;
    ]
