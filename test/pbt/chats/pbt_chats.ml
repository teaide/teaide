open QCheck2

(** What one turn of a seeded Ask thread says. *)
type spoken = Says | Answers | Fails

(** One thing the log records in a simulated run, over a few goals, agents, threads and decisions. *)
type op =
  | Create of int
  | Context of int * int  (** A goal started from a thread; thread 3 is one the list does not hold. *)
  | Spawn of int * int
  | Step of int
  | Ask of int
  | Answer of int  (** The decision asked this many before the last one, or an unknown one when none was asked. *)
  | Finish of int
  | Stop of int
  | End of int * Protocol.goal_ending
  | Follow of int
  | Question of int
  | Question_step of int
  | Question_done of int

let ulid at = Chat.Ulid.make ~time:(1_700_000_000_000 + at) ~entropy:(Printf.sprintf "thread%04d" at)
let goal n = Protocol.Goal_id (Printf.sprintf "g%d" n)
let agent n = Protocol.Agent_id (Printf.sprintf "a%d" n)
let thread n = Protocol.Conversation_id (Chat.Ulid.to_string (ulid n))

let thread_of n spoken =
  let author = Chat.Author.person ~key:"checkout:p1" ~name:"Ada" ~colour:"purple" in
  let event at change : Chat.Event.t =
    { id = ulid ((n * 100) + at + 1); conversation = ulid n; stamp = Chat.Stamp.next Chat.Stamp.zero ~now:(1_000_000 + (n * 100) + at); author; change }
  in
  let reply_to = ulid ((n * 100) + 1) in
  Chat.Conversation.of_events
    (event 0 (Titled (Printf.sprintf "Thread %d" n)))
    (List.mapi
       (fun at said ->
         event (at + 1)
           (Turn
              {
                turn =
                  (match said with
                  | Says -> Said { text = "why?"; context = [] }
                  | Answers -> Answered { reply_to; text = "because"; sources = []; tokens = 1 }
                  | Fails -> Unanswered { reply_to; fault = Ask_unanswered });
                quoted = None;
              }))
       spoken)

let endings = [ Protocol.Completed { merged = 1 }; Stopped; Plan_failed; No_work { reason = "nothing" }; Over_budget { spent = 2; budget = 1; over = None } ]

let op =
  Gen.(
    let small = int_range 0 3 and agents = int_range 0 5 in
    oneof_weighted
      [
        (3, map (fun g -> Create g) small);
        (2, map2 (fun g c -> Context (g, c)) small small);
        (4, map2 (fun a g -> Spawn (a, g)) agents small);
        (4, map (fun a -> Step a) agents);
        (4, map (fun a -> Ask a) agents);
        (3, map (fun n -> Answer n) (int_range 0 2));
        (2, map (fun a -> Finish a) agents);
        (1, map (fun a -> Stop a) agents);
        (1, map2 (fun g ending -> End (g, ending)) small (oneof_list endings));
        (1, map (fun g -> Follow g) small);
        (2, map (fun c -> Question c) small);
        (2, map (fun c -> Question_step c) small);
        (2, map (fun c -> Question_done c) small);
      ])

let scenario =
  Gen.(pair (list_size (int_range 0 3) (list_size (int_range 0 4) (oneof_list [ Says; Answers; Fails ]))) (list_size (int_range 0 40) op))

let events ops =
  let asked = ref 0 and questions = ref 0 in
  List.concat
    (List.mapi
       (fun seq op ->
         let at body : Protocol.event = { seq; ts = 2000. +. float_of_int seq; session = Session_id "s"; body } in
         let question n = Protocol.Question_id (Printf.sprintf "q%d" n) in
         List.map at
           (match op with
           | Create g -> [ Protocol.Goal_created { goal = goal g; text = Printf.sprintf "goal %d" g } ]
           | Context (g, c) ->
               [ Goal_contexted { goal = goal g; items = [ { source = Of_conversation { conversation = thread c }; fit = Whole; bytes = 1 } ] } ]
           | Spawn (a, g) -> [ Agent_spawned { agent = agent a; goal = goal g; parent = None; task = "t"; title = None; role = None } ]
           | Step a -> [ Agent_step { agent = agent a; step = seq; description = Printf.sprintf "step %d" seq } ]
           | Ask a ->
               incr asked;
               [ Decision_asked { decision = Decision_id (Printf.sprintf "d%d" !asked); agent = agent a; question = "which?"; options = [ "yes"; "no" ]; elsewhere = None } ]
           | Answer back -> [ Decision_answered { decision = Decision_id (Printf.sprintf "d%d" (if !asked = 0 then 99 else max 1 (!asked - back))); choice = "yes" } ]
           | Finish a -> [ Agent_finished { agent = agent a; summary = "done" } ]
           | Stop a -> [ Agent_stopped { agent = agent a; cause = Person_stopped } ]
           | End (g, ending) -> [ Goal_ended { goal = goal g; ending } ]
           | Follow g -> [ Goal_followed { goal = goal g; turn = seq; text = "again"; target = To_goal; by = None; comment = None } ]
           | Question c ->
               incr questions;
               [ Question_asked { question = question !questions; text = "why?"; items = []; conversation = Some (thread c); turn = None } ]
           | Question_step _ -> [ Question_step { question = question !questions; step = seq; description = "reading" } ]
           | Question_done _ -> [ Question_answered { question = question !questions; answer = "because"; sources = []; tokens = 1 } ]))
       ops)

let chats (spoken, ops) = (List.mapi thread_of spoken, events ops)

let needing (rows : Protocol.chat_row list) =
  List.filter_map (fun (row : Protocol.chat_row) -> match row.state with Chat_needs_you { decision; _ } -> Some decision | _ -> None) rows

let answered decision = function { Protocol.body = Decision_answered { decision = settled; _ }; _ } -> settled = decision | _ -> false

let created_before events at g =
  List.exists (fun (earlier, (e : Protocol.event)) -> earlier < at && match e.body with Goal_created { goal; _ } -> goal = g | _ -> false) events

let live events decision =
  let index = List.mapi (fun at event -> (at, event)) events in
  let spawned asker =
    List.find_map
      (fun (at, (e : Protocol.event)) -> match e.body with Agent_spawned { agent; goal; _ } when agent = asker && created_before index at goal -> Some (at, goal) | _ -> None)
      index
  in
  List.exists
    (fun (at, (event : Protocol.event)) ->
      match event.body with
      | Decision_asked { decision = asked; agent = asker; _ } when asked = decision -> (
          match spawned asker with
          | Some (spawn, g) when spawn < at ->
              not
                (List.exists
                   (fun (later, (e : Protocol.event)) ->
                     later > at
                     &&
                     match e.body with
                     | Goal_ended { goal; _ } -> goal = g
                     | Agent_stopped { agent; _ } -> agent = asker
                     | Decision_answered { decision = settled; _ } -> settled = decision
                     | _ -> false)
                   index)
          | Some _ | None -> false)
      | _ -> false)
    index

let asked events = List.sort_uniq compare (List.filter_map (fun (e : Protocol.event) -> match e.body with Decision_asked { decision; _ } -> Some decision | _ -> None) events)

let () =
  let count = Pbt.count 400 in
  let print (spoken, ops) = Printf.sprintf "%d threads, %d log events" (List.length spoken) (List.length ops) in
  Pbt.run
    [
      Test.make ~name:"chats: a decision shows in one chat at most, and only while it waits" ~count ~print scenario (fun scenario ->
          let threads, events = chats scenario in
          let shown = needing (Chats.rows (Chats.of_events events threads)) in
          List.length (List.sort_uniq compare shown) = List.length shown
          && List.for_all (fun decision -> live events decision && not (List.exists (answered decision) events)) shown);
      Test.make ~name:"chats: a chat needs you exactly when one of its agents waits on a decision" ~count ~print scenario (fun scenario ->
          let threads, events = chats scenario in
          (needing (Chats.rows (Chats.of_events events threads)) <> []) = List.exists (live events) (asked events));
      Test.make ~name:"chats: answering a shown decision takes it away everywhere, and a second answer changes nothing" ~count ~print scenario
        (fun scenario ->
          let threads, events = chats scenario in
          let t = Chats.of_events events threads in
          List.for_all
            (fun decision ->
              let answer seq : Protocol.event = { seq; ts = 9000. +. float_of_int seq; session = Session_id "s"; body = Decision_answered { decision; choice = "yes" } } in
              let once = Chats.of_events (events @ [ answer 1000 ]) threads and twice = Chats.of_events (events @ [ answer 1000; answer 1001 ]) threads in
              (not (List.mem decision (needing (Chats.rows once))))
              && Chats.rows once = Chats.rows twice
              && List.for_all (fun (row : Protocol.chat_row) -> Chats.shown once row.session = Chats.shown twice row.session) (Chats.rows once))
            (needing (Chats.rows t)));
      Test.make ~name:"chats: every goal and thread is one chat, a goal started from a listed thread is that thread's" ~count ~print scenario
        (fun ((spoken, _) as scenario) ->
          let threads, events = chats scenario in
          let goals =
            List.sort_uniq compare (List.filter_map (fun (e : Protocol.event) -> match e.body with Goal_created { goal; _ } -> Some goal | _ -> None) events)
          in
          let index = List.mapi (fun at event -> (at, event)) events in
          let started_from g =
            List.find_map
              (fun (at, (e : Protocol.event)) ->
                match e.body with
                | Goal_contexted { goal; items = { source = Of_conversation { conversation }; _ } :: _ } when goal = g && created_before index at g -> Some conversation
                | _ -> None)
              index
          in
          let listed c = List.exists (fun n -> thread n = c) (List.init (List.length spoken) Fun.id) in
          let rows = Chats.rows (Chats.of_events events threads) in
          let sessions = List.map (fun (row : Protocol.chat_row) -> row.session) rows in
          List.length (List.sort_uniq compare sessions) = List.length sessions
          && List.length rows = List.length threads + List.length (List.filter (fun g -> not (Option.fold ~none:false ~some:listed (started_from g))) goals));
      Test.make ~name:"chats: a thread with nothing in the log stands by its last turn" ~count ~print scenario (fun (spoken, _) ->
          let rows = Chats.rows (Chats.of_events [] (List.mapi thread_of spoken)) in
          List.for_all
            (fun (n, said) ->
              let expected : Protocol.chat_state =
                match List.rev said with Answers :: _ -> Chat_done | Fails :: _ -> Chat_failed | Says :: _ | [] -> Chat_idle
              in
              List.exists (fun (row : Protocol.chat_row) -> row.session = Thread_session { conversation = thread n } && row.state = expected) rows)
            (List.mapi (fun n said -> (n, said)) spoken));
      Test.make ~name:"chats: a chat's thread agrees with its row" ~count ~print scenario (fun scenario ->
          let threads, events = chats scenario in
          let t = Chats.of_events events threads in
          List.for_all
            (fun (row : Protocol.chat_row) ->
              Option.fold ~none:false ~some:(fun (shown : Protocol.chat_thread) -> shown.state = row.state && shown.title = row.title) (Chats.shown t row.session))
            (Chats.rows t));
    ]
