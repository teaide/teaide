(* People bring agents of one name into a chat at the same moment and speak to them while they work; the agents answer,
   fail or break. The room opens once, everybody has an agent and a lane of their own, every message is one turn that ends
   once, in the order it was said, and what an agent wrote in a turn it finished is in the room's branch. *)
open QCheck2
open Lwt.Syntax

(** How an agent takes a message once it has written its file. *)
type takes = Answers | Fails | Breaks [@@deriving show { with_path = false }]

type message = { by : int; to_ : int; takes : takes; after : int; pause : int } [@@deriving show { with_path = false }]

let people : Protocol.steerer array =
  [| { person = "ada"; name = "Ada" }; { person = "gleb"; name = "Глеб" }; { person = "ivan"; name = "Иван" }; { person = "ada2"; name = "Ada" } |]

let terms : Protocol.brought_terms = { sight = Sight_every_chat; requests = Requests_allowed; skills = Skills_off; spend = 1000; joining = None }

let holds (title, messages) =
  let dir = Chat_world.project () in
  let world = Chat_world.started dir in
  let rooms =
    Rooms.create world.log ~session:Chat_world.session ~agents:world.agents ~project:dir ~words:(Converse.spoken world.converse) ~sight:(fun _ -> Lanes.Catchup.Every_chat)
  in
  let conversation = Protocol.Conversation_id "01J00000000000000000000000" in
  let chat () = Lwt.return_ok { Rooms.checkout = dir; title; owner = people.(0); agent = None } in
  let room () = Option.get (Rooms.found rooms conversation) in
  let lanes f = Lwt.map (function Ok value -> value | Error (`Lanes error) -> failwith (Lanes.Repo.report error)) f in
  let bodies () = List.map (fun (event : Protocol.event) -> event.body) (Log.since world.log 0) in
  let count f = List.length (List.filter f (bodies ())) in
  let words at = Printf.sprintf "w%d" at in
  let file at = Printf.sprintf "отчёт %d é.txt" at in
  let afar key (_ : Protocol.room_party) =
    {
      Agents.think =
        (fun ~briefing:_ text ->
          let at = Scanf.sscanf text "w%d" Fun.id in
          let { takes; after; _ } = List.nth messages at in
          let* () = Duration.sleep (Duration.of_ms after) in
          let* repo = lanes (Lanes.Repo.room ~project:dir ~branch:(room ()).branch) in
          let* lane = lanes (Lanes.Repo.lane repo ~name:key) in
          Out_channel.with_open_bin (Filename.concat (Lanes.Repo.folder lane) (file at)) (fun channel -> Out_channel.output_string channel (words at));
          match takes with Answers -> Lwt.return_ok ("Did " ^ words at) | Fails -> Lwt.return_error "it failed" | Breaks -> Lwt.fail_with "it broke");
      runs = (fun _ -> Lwt.return Device.Declines);
    }
  in
  let said =
    Lwt_main.run
      (let* keys =
         Lwt_list.map_p
           (fun owner ->
             let+ brought =
               Rooms.brought rooms ~chat conversation ~owner ~name:"Codex" ~brand:"openai" ~model:"m"
                 { device = "d"; email = owner.Protocol.person ^ "@example.com"; runtime = Runtime_codex; terms; skills = []; state = Brought_working }
             in
             Result.fold ~ok:Fun.id ~error:(fun problem -> failwith (Protocol.problem_name problem)) brought)
           (Array.to_list people)
       in
       List.iter (fun key -> Rooms.reached rooms conversation ~agent:key (Some (afar key))) keys;
       let* sent =
         Lwt_list.mapi_s
           (fun at { by; to_; pause; _ } ->
             let text, addressed = match by = to_ with true -> ("@Codex " ^ words at, None) | false -> (words at, Some (List.nth keys to_)) in
             let taking =
               match Rooms.heard rooms ~by:people.(by) ~chat ~said:(fun () -> Lwt.return_ok ()) ~addressed conversation text with
               | Taken taking -> taking
               | Not_a_room -> failwith "not a room"
             in
             let+ () = match pause with 0 -> Lwt.return_unit | ms -> Duration.sleep (Duration.of_ms ms) in
             (List.nth keys to_, words at, taking))
           messages
       in
       let* () = Lwt_list.iter_p (fun (_, _, taking) -> Lwt.map (Result.iter_error (fun problem -> failwith (Protocol.problem_name problem))) taking) sent in
       let rec quiet () =
         match count (function Protocol.Room_turn_ended _ -> true | _ -> false) >= List.length messages && (room ()).working = [] with
         | true -> Lwt.return `Quiet
         | false -> Lwt.bind (Duration.sleep (Duration.of_ms 10)) quiet
       in
       let* came = Duration.timeout (Duration.of_seconds 20.) ~late:`Never_quiet (quiet ()) in
       let+ () = Duration.sleep (Duration.of_ms 20) in
       if came = `Never_quiet then Test.fail_report "an agent still works";
       List.map (fun (key, word, _) -> (key, word)) sent)
  in
  let keys = List.map (fun (agent : Protocol.room_agent) -> agent.key) (room ()).agents in
  if count (function Protocol.Room_opened _ -> true | _ -> false) <> 1 then Test.fail_report "the room opened more than once";
  if List.length (List.sort_uniq String.compare keys) <> Array.length people then Test.fail_reportf "people share an agent: %s" (String.concat " " keys);
  List.iter
    (fun key ->
      let turns = List.filter_map (function Protocol.Room_turn_began { agent; _ } when agent = key -> Some `Began | Room_turn_ended { agent; _ } when agent = key -> Some `Ended | _ -> None) (bodies ()) in
      let mine = List.filter_map (fun (to_, word) -> if String.equal to_ key then Some word else None) said in
      if turns <> List.concat_map (fun _ -> [ `Began; `Ended ]) mine then Test.fail_reportf "%s took %d messages in %d steps of turns" key (List.length mine) (List.length turns);
      let answered = List.filter_map (function Protocol.Room_spoke { agent; text; _ } when agent = key -> Some text | _ -> None) (bodies ()) in
      let expected = List.filter_map (fun word -> match (List.nth messages (Scanf.sscanf word "w%d" Fun.id)).takes with Answers -> Some ("Did " ^ word) | Fails | Breaks -> None) mine in
      if answered <> expected then Test.fail_reportf "%s answered %s, not %s" key (String.concat ", " answered) (String.concat ", " expected))
    keys;
  let edited = List.filter_map (function Protocol.Room_edited { path; _ } -> Some path | _ -> None) (bodies ()) in
  List.iter (fun path -> if not (List.exists (String.equal path) (List.mapi (fun at _ -> file at) messages)) then Test.fail_reportf "an agent edited %S" path) edited;
  List.for_all
    (fun (at, { takes; _ }) ->
      takes <> Answers
      || Sys.command (Printf.sprintf "cd %s && git cat-file -e %s 2>/dev/null" (Filename.quote dir) (Filename.quote ((room ()).branch ^ ":" ^ file at))) = 0
      || Test.fail_reportf "the room's branch lost %s" (words at))
    (List.mapi (fun at message -> (at, message)) messages)

let () =
  let message =
    Gen.(
      let who = int_range 0 (Array.length people - 1) in
      let takes = oneof_weighted [ (4, pure Answers); (1, pure Fails); (1, pure Breaks) ] in
      map3 (fun (by, to_) takes (after, pause) -> { by; to_; takes; after; pause }) (oneof [ pair who who; map (fun one -> (one, one)) who ]) takes
        (pair (int_range 0 40) (oneof_weighted [ (2, pure 0); (1, int_range 0 60) ])))
  in
  Pbt.run
    [
      Test.make ~name:"a room opens once, each person's agent is their own, and every message is one turn that ends once with its work merged" ~count:(Pbt.count 12)
        ~print:Print.(pair string (list show_message))
        Gen.(pair (oneof_list [ "Main"; "Fix the parser"; "Почини"; "" ]) (list_size (int_range 0 7) message))
        holds;
    ]
