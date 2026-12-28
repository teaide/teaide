(* What an agent asks the person, over any order of asks, answers and ends: a card is on a screen exactly while somebody
   waits for its answer, and nothing the run before this one asked or worked on outlives it. *)
open QCheck2

type kind = Asks.kind = Decision | Run | Capability [@@deriving show { with_path = false }]

(** Who asks: an agent of goal 0 or 1, the turn of a chat, or an agent in a room. *)
type asker = Agent of int | Turn of int | Roommate of int [@@deriving show { with_path = false }]

type op =
  | Ask of asker * kind
  | Answer of int  (** The ask this many before the newest. *)
  | Stop of asker
  | Fail of asker
  | End_goal of int
[@@deriving show { with_path = false }]

let () =
  let ulid at = Chat.Ulid.make ~time:(1_700_000_000_000 + at) ~entropy:(Printf.sprintf "thread%04d" at) in
  let conversation n = Protocol.Conversation_id (Chat.Ulid.to_string (ulid n)) in
  let room = conversation 2 in
  let agent n = Protocol.Agent_id (Printf.sprintf "a%d" n) and goal n = Protocol.Goal_id (Printf.sprintf "g%d" n) and question n = Protocol.Question_id (Printf.sprintf "k%d" n) in
  let decision n = Protocol.Decision_id (Printf.sprintf "d%d" n) in
  let person : Protocol.steerer = { person = "ada"; name = "Ada" } in
  let threads =
    List.init 3 (fun n ->
        let event at change : Chat.Event.t =
          {
            id = ulid ((n * 100) + at + 10);
            conversation = ulid n;
            stamp = Chat.Stamp.next Chat.Stamp.zero ~now:(1_000_000 + (n * 100) + at);
            author = Chat.Author.person ~key:"ada" ~name:"Ada" ~colour:"purple";
            change;
          }
        in
        Chat.Conversation.of_events (event 0 (Titled "Thread")) [ event 1 (Turn { turn = Said { text = "why?"; context = [] }; quoted = None }) ])
  in
  let numbered = List.mapi (fun seq body : Protocol.event -> { seq = seq + 1; ts = 2_000_000_000. +. float_of_int seq; session = Session_id "s"; body }) in
  let opening =
    List.concat_map
      (fun n -> [ Protocol.Goal_created { goal = goal n; text = "work" }; Goal_launched { goal = goal n; branch = "b"; budget = 1000; model = "m" } ])
      [ 0; 1 ]
    @ List.init 4 (fun n -> Protocol.Agent_spawned { agent = agent n; goal = goal (n mod 2); parent = None; task = "t"; title = None; role = None })
    @ List.init 2 (fun n -> Protocol.Question_asked { question = question n; text = "why?"; items = []; conversation = Some (conversation n); turn = None })
    @ Protocol.Room_opened { conversation = room; branch = "room"; head = "h"; owner = person }
      :: List.init 2 (fun n -> Protocol.Room_turn_began { conversation = room; agent = string_of_int n; answering = Party_person { by = person }; hops = 0 })
  in
  let asks_of ops =
    let step (asked, over, bodies) op =
      let gone asker = List.mem asker over in
      match op with
      | Ask (asker, _) when gone asker -> (asked, over, bodies)
      | Ask (asker, kind) ->
          let ask = decision (List.length asked) in
          let capability asker = Protocol.Capability_asked { ask; asker; capability = Capability_projects { folder = "/p" }; why = "to look"; command = None } in
          let kind, body =
            match (asker, kind) with
            | Agent n, Decision -> (Decision, Protocol.Decision_asked { decision = ask; agent = agent n; question = "which?"; options = [ "yes" ]; elsewhere = None; command = None })
            | Agent n, Run -> (Run, Run_asked { ask; agent = agent n; commands = [ "make" ]; folder = "/p" })
            | Agent n, Capability -> (Capability, capability (Asked_by_agent { agent = agent n }))
            | Turn n, _ -> (Capability, capability (Asked_by_question { question = question n }))
            | Roommate n, _ -> (Capability, capability (Asked_by_room { conversation = room; agent = string_of_int n; name = "Codex" }))
          in
          (asked @ [ (ask, kind) ], over, bodies @ [ body ])
      | Answer back ->
          ( asked,
            over,
            bodies
            @ Option.fold ~none:[]
                ~some:(fun (ask, kind) ->
                  match kind with
                  | Decision -> [ Protocol.Decision_answered { decision = ask; choice = "yes"; by = None } ]
                  | Run -> [ Run_answered { ask; answer = Run_allowed } ]
                  | Capability -> [ Capability_answered { ask; answer = Capability_once } ])
                (List.nth_opt (List.rev asked) back) )
      | Stop asker | Fail asker ->
          let ended =
            match (asker, op) with
            | Agent n, Stop _ -> Protocol.Agent_stopped { agent = agent n; cause = Person_stopped }
            | Agent n, _ -> Agent_failed { agent = agent n; reason = "broke"; report = None }
            | Turn n, Stop _ -> Question_answered { question = question n; answer = "because"; sources = []; tokens = 1; cost_usd = None }
            | Turn n, _ -> Question_failed { question = question n; fault = Ask_unanswered }
            | Roommate n, _ -> Room_turn_ended { conversation = room; agent = string_of_int n; failure = None }
          in
          (asked, asker :: over, bodies @ [ ended ])
      | End_goal n -> (asked, Agent n :: Agent (n + 2) :: over, bodies @ [ Protocol.Goal_ended { goal = goal n; ending = Stopped } ])
    in
    let asked, _, bodies = List.fold_left step ([], [], opening) ops in
    (asked, bodies)
  in
  let shown bodies =
    List.filter_map
      (fun (row : Protocol.chat_row) ->
        match row.state with
        | Chat_needs_you { decision; _ } -> Some (decision, Decision)
        | Chat_needs_run { ask; _ } -> Some (ask, Run)
        | Chat_needs_capability { ask; _ } -> Some (ask, Capability)
        | _ -> None)
      (Chats.rows (Chats.of_events (numbered bodies) threads))
  in
  let answer (ask, kind) =
    match kind with
    | Decision -> Protocol.Decision_answered { decision = ask; choice = "yes"; by = None }
    | Run -> Run_answered { ask; answer = Run_allowed }
    | Capability -> Capability_answered { ask; answer = Capability_once }
  in
  let op =
    Gen.(
      let asker = oneof_weighted [ (4, map (fun n -> Agent n) (int_range 0 3)); (2, map (fun n -> Turn n) (int_range 0 1)); (2, map (fun n -> Roommate n) (int_range 0 1)) ] in
      oneof_weighted
        [
          (6, map2 (fun asker kind -> Ask (asker, kind)) asker (oneof_list [ Decision; Run; Capability ]));
          (3, map (fun back -> Answer back) (int_range 0 3));
          (1, map (fun asker -> Stop asker) asker);
          (1, map (fun asker -> Fail asker) asker);
          (1, map (fun n -> End_goal n) (int_range 0 1));
        ])
  in
  let ops = Gen.(list_size (int_range 0 25) op) and print = Print.list show_op in
  let held = ref None in
  Pbt.run
    [
      Test.make ~name:"a chat shows a card exactly while somebody waits for its answer" ~count:(Pbt.count 500) ~print ops (fun ops ->
          let asked, bodies = asks_of ops in
          let waits bodies (ask, kind) = Asks.standing (numbered bodies) kind ask = Waits in
          let rec drained bodies left =
            match (shown bodies, left) with
            | [], _ | _, 0 -> bodies
            | cards, _ ->
                if not (List.for_all (waits bodies) cards) then Test.fail_report "a chat shows a card nobody waits on";
                drained (bodies @ List.map answer cards) (left - 1)
          in
          let after = drained bodies (List.length asked + 1) in
          (not (List.exists (waits after) asked)) || Test.fail_report "somebody waits on a card no chat shows");
      Test.make ~name:"an ask takes only the kind of answer it wants, and one never made takes none" ~count:(Pbt.count 200) ~print ops (fun ops ->
          let asked, bodies = asks_of ops in
          let events = numbered bodies in
          List.for_all (fun (ask, kind) -> List.for_all (fun other -> other = kind || Asks.standing events other ask = Unasked) [ Decision; Run; Capability ]) asked
          && Asks.standing events Decision (decision 99) = Unasked);
      Test.make ~name:"a room works on nothing after a start, and every other start changes nothing" ~count:(Pbt.count 200) ~print ops (fun ops ->
          let _, bodies = asks_of ops in
          let closed = bodies @ Lanes.Room.cut_off ~words:(fun _ -> []) (numbered bodies) in
          let rooms = Lanes.Room.of_events (numbered closed) in
          Option.fold ~none:false ~some:(fun (found : Lanes.Room.t) -> found.working = []) (Lanes.Room.find rooms room) && Lanes.Room.cut_off ~words:(fun _ -> []) (numbered closed) = []);
      (let moment = Gen.(oneof_weighted [ (3, pure `Said); (3, pure `Turn); (1, pure `Joined) ]) in
       Test.make ~name:"wherever a run ends, a person's last words in a room are followed by a turn or by why there is none, once" ~count:(Pbt.count 200)
         ~print:(Print.list (function `Said -> "said" | `Turn -> "turn begins or ends" | `Joined -> "joined"))
         Gen.(list_size (int_range 0 8) moment)
         (fun moments ->
           let opened = Protocol.Room_opened { conversation = room; branch = "room"; head = "h"; owner = person } in
           let turned works = match works with `Works -> Protocol.Room_turn_ended { conversation = room; agent = "0"; failure = None } | `Idle -> Room_turn_began { conversation = room; agent = "0"; answering = Party_person { by = person }; hops = 0 } in
           let _, events, said =
             List.fold_left
               (fun (works, events, said) moment ->
                 let next body = events @ [ body ] in
                 match moment with
                 | `Said -> (works, events, (List.hd (List.rev (numbered events))).ts +. 0.5 :: said)
                 | `Turn -> ((match works with `Works -> `Idle | `Idle -> `Works), next (turned works), said)
                 | `Joined -> (works, next (Room_agents_set { conversation = room; agents = Room_agent_only; by = person }), said))
               (`Idle, [ opened ], []) moments
           in
           let words _ = List.rev_map (fun at -> { Lanes.Catchup.at; chat = "c"; speaker = Person "Ada"; words = "hi" }) said in
           let closed = events @ Lanes.Room.cut_off ~words (numbered events) in
           let after at = List.exists (fun (event : Protocol.event) -> event.ts > at && match event.body with Room_turn_began _ | Room_turn_ended _ -> true | _ -> false) (numbered closed) in
           let heard = List.for_all after (List.take 1 said) in
           (heard || Test.fail_report "the last words are followed by nothing")
           && (Lanes.Room.cut_off ~words (numbered closed) = [] || Test.fail_report "another start says it again")
           && (List.length closed - List.length events <= 1 || Test.fail_report "one end is told twice")));
      (let moment = Gen.(oneof_weighted [ (3, pure `Grows); (1, pure `Answered); (2, pure `Turns); (1, pure `Cancelled) ]) in
       let print = Print.list (function `Grows -> "grows" | `Answered -> "answered" | `Turns -> "turns" | `Cancelled -> "cancelled") in
       Test.make ~name:"who awaits an event gets the first that answers or is let go at once, and looks at the log no more" ~count:(Pbt.count 300) ~print
         Gen.(list_size (int_range 0 12) moment)
         (fun moments ->
           Option.iter Log.close !held;
           let log = Result.get_ok (Log.open_ ~dir:(Pbt.temp_dir "teaide-pbt-asks")) and session = Protocol.Session_id "s" in
           held := Some log;
           let append agents = ignore (Log.append log ~session (Protocol.Goal_ended { goal = Goal_id agents; ending = Stopped })) in
           let looks = ref 0 in
           let awaited =
             Log.awaited log ~from:0 (fun body ->
                 incr looks;
                 match body with Protocol.Goal_ended { goal = Goal_id "answer"; _ } -> Some () | _ -> None)
           in
           let turn () = Lwt_main.run (Lwt.bind (Lwt.pause ()) Lwt.pause) in
           let rec lived = function
             | [] -> `Neither
             | `Answered :: _ -> append "answer"; turn (); `Answered
             | `Cancelled :: _ -> Lwt.cancel awaited; `Cancelled
             | `Grows :: rest -> append "other"; lived rest
             | `Turns :: rest -> turn (); lived rest
           in
           let ended = lived moments in
           turn ();
           (match (ended, Lwt.state awaited) with
           | `Neither, Sleep | `Answered, Return () | `Cancelled, Fail Lwt.Canceled -> ()
           | `Cancelled, Sleep -> Test.fail_report "it was let go and awaits still"
           | (`Neither | `Answered | `Cancelled), (Sleep | Return () | Fail _) -> Test.fail_report "it ended otherwise than its log");
           let before = !looks in
           append "other";
           turn ();
           ended = `Neither || !looks = before || Test.fail_report "it is over and looks at the log still"));
      (let card = Gen.(triple (oneof_weighted [ (4, pure `Asks); (1, pure `Offers) ]) (oneof_list [ `Agent; `Widget; `Teaide; `Review ]) (oneof [ pure None; map Option.some (int_range 0 1) ])) in
       Test.make ~name:"what goes withdraws its own cards once, and only an offer outlives the run that made it" ~count:(Pbt.count 200)
         Gen.(triple (list_size (int_range 0 8) card) (list_size (int_range 0 4) card) (oneof [ pure None; map Option.some (int_range 0 1) ]))
         (fun (earlier, later, gone) ->
           Option.iter Log.close !held;
           let dir = Pbt.temp_dir "teaide-pbt-asks" and session = Protocol.Session_id "s" in
           let logged () =
             let log = Result.get_ok (Log.open_ ~dir) in
             held := Some log;
             log
           in
           let put log first cards =
             List.iteri
               (fun at (kind, asker, of_turn) ->
                 let asker : Protocol.asker =
                   match asker with `Agent -> For_agent (agent 0) | `Widget -> For_widget (Widget_id "Shop") | `Teaide -> For_teaide | `Review -> For_review (Pull_id "a/b#1")
                 in
                 let named = string_of_int (first + at) in
                 match kind with
                 | `Offers -> Consent.offer log ~session asker (Toolchain_switch { switch = named; ocaml = "5.4.0"; server = "ocamllsp" })
                 | `Asks ->
                     let call = Protocol.Integration_call { integration = "terminal"; tool = "run_command"; arguments = `Assoc [ ("command", `String ("rm -rf build" ^ named)) ] } in
                     Lwt.async (fun () -> Lwt.map ignore (Consent.ask ?question:(Option.map question of_turn) log ~session asker (Plain call))))
               cards
           in
           let first = logged () in
           put first 0 earlier;
           let log =
             match gone with
             | Some _ -> first
             | None ->
                 Log.close first;
                 logged ()
           in
           put log 100 later;
           let gone = Option.fold ~none:Consent.Last_run ~some:(fun n -> Consent.Turn (question n)) gone in
           Consent.withdraw log ~session gone;
           Consent.withdraw log ~session gone;
           let outcomes = List.filter_map (fun (event : Protocol.event) -> match event.body with Consent_answered { consent = Consent_id id; _ } -> Some id | _ -> None) (Log.since log 0) in
           let ids = List.filter_map (fun (event : Protocol.event) -> match event.body with Consent_asked { consent = Consent_id id; _ } -> Some id | _ -> None) (Log.since log 0) in
           let left run (kind, _, of_turn) =
             match (gone, kind, run) with
             | Consent.Turn over, `Asks, _ -> Option.map question of_turn = Some over
             | Turn _, `Offers, _ | Last_run, `Offers, _ | Last_run, `Asks, `This_run -> false
             | Last_run, `Asks, `Before -> true
           in
           let expected = List.map (left `Before) earlier @ List.map (left `This_run) later in
           List.sort compare outcomes = List.sort compare (List.filter_map (fun (id, left) -> if left then Some id else None) (List.combine ids expected))));
    ]
