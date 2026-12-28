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
  | Fail of int * string
  | Stop of int
  | End of int * Protocol.goal_ending
  | Follow of int
  | Question of int
  | Question_step of int
  | Question_done of int
  | Open_project of int  (** The goal opened a project's folder, as words that open a project do. *)

let ulid at = Chat.Ulid.make ~time:(1_700_000_000_000 + at) ~entropy:(Printf.sprintf "thread%04d" at)
let goal n = Protocol.Goal_id (Printf.sprintf "g%d" n)
let agent n = Protocol.Agent_id (Printf.sprintf "a%d" n)
let thread n = Protocol.Conversation_id (Chat.Ulid.to_string (ulid n))

let thread_of ?reply_to ?(put = []) n spoken =
  let author = Chat.Author.person ~key:"checkout:p1" ~name:"Ada" ~colour:"purple" in
  let event ?(author = author) at change : Chat.Event.t =
    { id = ulid ((n * 100) + at + 1); conversation = ulid n; stamp = Chat.Stamp.next Chat.Stamp.zero ~now:(1_000_000 + (n * 100) + at); author; change }
  in
  let reply_to = Option.value ~default:(ulid ((n * 100) + 1)) reply_to in
  Chat.Conversation.of_events
    (event 0 (Titled (Printf.sprintf "Thread %d" n)))
    (List.mapi
       (fun at said ->
         let author =
           match said with
           | Says -> author
           | Answers -> Chat.Author.assistant ~model:("model-" ^ string_of_int at)
           | Fails -> Chat.Author.assistant ~model:"Ask"
         in
         event ~author (at + 1)
           (Turn
              {
                turn =
                  (match said with
                  | Says -> Said { text = "why?"; context = [] }
                  | Answers -> Answered { reply_to; text = "because"; sources = []; tokens = 1 }
                  | Fails -> Unanswered { reply_to; fault = Ask_unanswered });
                quoted = None;
              }))
       spoken
    @ List.mapi (fun at change -> event (List.length spoken + at + 1) change) put)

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
        (1, map (fun g -> Open_project g) small);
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
               [ Decision_asked { decision = Decision_id (Printf.sprintf "d%d" !asked); agent = agent a; question = "which?"; options = [ "yes"; "no" ]; elsewhere = None; command = None } ]
           | Answer back -> [ Decision_answered { decision = Decision_id (Printf.sprintf "d%d" (if !asked = 0 then 99 else max 1 (!asked - back))); choice = "yes"; by = None } ]
           | Finish a -> [ Agent_finished { agent = agent a; summary = "done" } ]
           | Fail (a, reason) -> [ Agent_failed { agent = agent a; reason; report = None } ]
           | Stop a -> [ Agent_stopped { agent = agent a; cause = Person_stopped } ]
           | End (g, ending) -> [ Goal_ended { goal = goal g; ending } ]
           | Follow g -> [ Goal_followed { goal = goal g; turn = seq; text = "again"; target = To_goal; by = None; comment = None } ]
           | Question c ->
               incr questions;
               [ Question_asked { question = question !questions; text = "why?"; items = []; conversation = Some (thread c); turn = None } ]
           | Question_step _ -> [ Question_step { question = question !questions; step = seq; description = "reading" } ]
           | Question_done _ -> [ Question_answered { question = question !questions; answer = "because"; sources = []; tokens = 1; cost_usd = None } ]
           | Open_project g -> [ Workspace_suggested { goal = goal g; project = "sqlgg"; choices = []; direct = Some "/w/sqlgg" } ]))
       ops)

let chats (spoken, ops) = (List.mapi thread_of spoken, events ops)

let action =
  Gen.(
    let word = string_size ~gen:(oneof_list [ 'a'; 'b'; '/'; '.' ]) (int_range 1 8) in
    oneof
      [
        map2 (fun path lines -> Protocol.Action_read { path; lines }) word (option nat_small);
        map2 (fun pattern matches -> Protocol.Action_searched { pattern; matches }) word nat_small;
        map3
          (fun command code output ->
            Protocol.Action_ran { command; why = None; outcome = (if code = 0 then Ran_done { seconds = 1. } else Ran_failed { code }); output })
          word (int_range 0 2) word;
      ])

let acted_entries entries = List.filter_map (function Protocol.Chat_acted { action } -> Some action | _ -> None) entries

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
      Test.make ~name:"chats: only the turn's verified widget gets a running line and Undo" ~count
        Gen.(pair (list (oneof_list [ `Drawn; `Failed ])) (oneof_list [ `Draft; `Kept; `Undone ]))
        (fun (noise, ending) ->
          let open Protocol in
          let question = Question_id "qwidget" and widget = Widget_id "Counter" and conversation = thread 0 in
          let asked = Question_asked { question; text = "why?"; items = []; conversation = Some conversation; turn = Some (Chat.Ulid.to_string (ulid 2)) } in
          let noise =
            List.map
              (function `Drawn -> Widget_live { widget; shape = Card_shape; parts = [] } | `Failed -> Widget_failed { widget; failure = Budget_exhausted })
              noise
          in
          let kept = Question_widget { question; widget; source = "module Counter exposing (main)"; previous = None } in
          let ended = match ending with `Draft -> [] | `Kept -> [ kept ] | `Undone -> [ kept; Question_widget_undone { question; widget } ] in
          let events =
            List.mapi (fun at body -> { seq = at + 1; ts = 2_000. +. float_of_int at; session = Session_id "s"; body })
              (asked :: noise @ ended)
          in
          Option.fold ~none:false ~some:(fun (view : chat_thread) ->
              List.filter_map
                (function
                  | Chat_widget_running shown when shown.question = question && shown.widget = widget -> Some `Kept
                  | Chat_widget_undone _ -> Some `Undone
                  | _ -> None)
                view.entries
              = (match ending with `Draft -> [] | (`Kept | `Undone) as ending -> [ ending ]))
            (Chats.shown (Chats.of_events events [ thread_of 0 [ Says ] ]) (Thread_session { conversation })));
      Test.make ~name:"chats: a thread whose question waits on any consent of the person's, network, microphone or toolchain, stands as needing them" ~count
        Gen.(list_size (int_range 0 4) (pair (oneof_list [ `Network; `Microphone; `Toolchain ]) (oneof_list [ `Open; `Answered ])))
        (fun consents ->
          let open Protocol in
          let question = Question_id "qconsent" and conversation = thread 0 in
          let asked n kind =
            Consent_asked
              {
                consent = Consent_id (Printf.sprintf "c%d" n);
                asker = For_widget (Widget_id "Uptime");
                call =
                  (match kind with
                  | `Network -> Teagent_question { question = "Fetch data from 127.0.0.1" }
                  | `Microphone -> Microphone_call { clip = Clip_id "clip" }
                  | `Toolchain -> Toolchain_switch { switch = "default"; ocaml = "5.4.0"; server = "ocamllsp" });
                steered = None;
                reach = None;
                said = None;
                control = None;
                binds = None;
                question = Some question;
              }
          in
          let events =
            List.mapi
              (fun seq body -> { seq = seq + 1; ts = 2_000. +. float_of_int seq; session = Session_id "s"; body })
              (Question_asked { question; text = "why?"; items = []; conversation = Some conversation; turn = Some (Chat.Ulid.to_string (ulid 2)) }
              :: List.concat
                   (List.mapi
                      (fun n (kind, answer) ->
                        asked n kind
                        :: (match answer with `Open -> [] | `Answered -> [ Consent_answered { consent = Consent_id (Printf.sprintf "c%d" n); grant = Once; by = None } ]))
                      consents))
          in
          let waits = List.exists (fun (_, answer) -> answer = `Open) consents in
          List.for_all
            (fun (row : chat_row) -> match row.state with Chat_needs_consent { question = asked; _ } -> waits && asked = question | _ -> not waits)
            (Chats.rows (Chats.of_events events [ thread_of 0 [ Says ] ])));
      Test.make ~name:"chats: while a turn waits on any of the person's answers its chat asks for one of them, and answering what it asks ends every wait" ~count
        ~print:Print.(list (option int))
        Gen.(list_size (int_range 1 15) (option ~ratio:0.6 nat_small))
        (fun steps ->
          let open Protocol in
          let conversation = Conversation_id (Chat.Ulid.to_string (ulid 1)) and question = Question_id "q1" in
          let logged = ref [] in
          let log body = logged := !logged @ [ { seq = List.length !logged; ts = 2000. +. float_of_int (List.length !logged); session = Session_id "s"; body } ] in
          let asks () =
            List.filter
              (fun ask -> not (List.exists (fun event -> match event.body with Capability_answered { ask = answered; _ } -> answered = ask | _ -> false) !logged))
              (List.filter_map (fun event -> match event.body with Capability_asked { ask; _ } -> Some ask | _ -> None) !logged)
          in
          let answered ask = log (Capability_answered { ask; answer = Capability_once }) in
          let shown () =
            List.find_map (fun (row : chat_row) -> match row.state with Chat_needs_capability { ask; _ } -> Some ask | _ -> None)
              (Chats.rows (Chats.of_events !logged [ thread_of 1 [ Says ] ]))
          in
          let right () =
            match (shown (), asks ()) with
            | None, [] -> true
            | Some ask, open_ when List.mem ask open_ -> true
            | None, _ :: _ -> Test.fail_report "the turn waits and its chat does not say on what"
            | Some _, _ -> Test.fail_report "the chat asks what is answered"
          in
          log (Question_asked { question; text = "why?"; items = []; conversation = Some conversation; turn = Some (Chat.Ulid.to_string (ulid 2)) });
          let rec through () = match shown () with None -> right () | Some ask -> right () && (answered ask; through ()) in
          List.for_all
            (fun step ->
              (match (step, asks ()) with
              | Some at, (_ :: _ as open_) -> answered (List.nth open_ (at mod List.length open_))
              | (None | Some _), _ ->
                  log
                    (Capability_asked
                       { ask = Decision_id (Printf.sprintf "c%d" (List.length !logged)); asker = Asked_by_question { question }; capability = Capability_reading { reading = Reading_runs }; why = "Run it?"; command = None }));
              right ())
            steps
          && through ());
      Test.make ~name:"chats: each public reply stays in place while its deltas arrive between tools" ~count
        Gen.(pair (list_size (int_range 1 5) action) (list_size (int_range 1 5) action))
        (fun (before, after) ->
          let open Protocol in
          let question = Question_id "qpreview" and conversation = thread 0 in
          let note item text = Question_message { question; item = Some item; text } in
          let acted action = Question_acted { question; action } in
          let said = "The preview is running." and question_for_person = "Which layout should I use?" in
          let events =
            List.mapi
              (fun seq body -> { seq; ts = 1_000. +. (float_of_int seq /. 100_000.); session = Session_id "s"; body })
              ([ Question_asked { question; text = "why?"; items = []; conversation = Some conversation; turn = Some (Chat.Ulid.to_string (ulid 2)) };
                 Question_step { question; step = 1; description = "Preparing the preview" };
                 note "first" "The preview" ]
               @ List.map acted before
               @ [ note "first" said; note "second" question_for_person ]
               @ List.map acted after
               @ [ note "final" "because"; Question_answered { question; answer = "because"; sources = []; tokens = 1; cost_usd = None } ])
          in
          Option.fold ~none:false ~some:(fun (view : chat_thread) ->
              List.filter_map
                (function
                  | Chat_activity { steps } -> Some (`Activity steps)
                  | Chat_answered { text; _ } -> Some (`Words text)
                  | Chat_acted { action } -> Some (`Tool action)
                  | _ -> None)
                view.entries
              = [ `Activity [ "Preparing the preview" ]; `Words said ] @ List.map (fun call -> `Tool call) before
                @ [ `Words question_for_person ] @ List.map (fun call -> `Tool call) after @ [ `Words "because" ])
            (Chats.shown (Chats.of_events events [ thread_of ~reply_to:(ulid 2) 0 [ Says; Answers ] ]) (Thread_session { conversation })));
      Test.make ~name:"chats: a turn's plan keeps its steps in order and times each from when it began, and nothing runs once the turn is over" ~count
        Gen.(pair (list_size (int_range 1 8) (list_size (return 3) (oneof_list Protocol.[ Step_todo; Step_doing; Step_done ]))) (oneof_list [ `Going; `Over ]))
        (fun (calls, turn) ->
          let open Protocol in
          let question = Question_id "qplan" and conversation = thread 0 in
          let titles = [ "Read"; "Test"; "Fix" ] in
          let events =
            List.mapi
              (fun seq body -> { seq; ts = 1_000. +. float_of_int seq; session = Session_id "s"; body })
              ((Question_asked { question; text = "why?"; items = []; conversation = Some conversation; turn = Some (Chat.Ulid.to_string (ulid 2)) }
               :: List.map (fun stages -> Question_planned { question; steps = List.map2 (fun title stage -> { title; stage }) titles stages }) calls)
              @ match turn with `Going -> [] | `Over -> [ Question_answered { question; answer = "because"; sources = []; tokens = 1; cost_usd = None } ])
          in
          let expected index title =
            let seen = List.mapi (fun call stages -> (1_001. +. float_of_int call, List.nth stages index)) calls in
            let began =
              List.fold_left
                (fun known (at, stage) ->
                  match (stage, known) with
                    | Step_todo, _ -> `Waiting
                    | Step_doing, `Since from -> `Since from
                    | Step_doing, (`Waiting | `Took _) -> `Since at
                    | Step_done, `Since from -> `Took (Some (at -. from))
                    | Step_done, `Waiting -> `Took None
                    | Step_done, `Took took -> `Took took)
                `Waiting seen
            in
            {
              title;
              progress =
                (match (began, turn) with
                | `Waiting, _ | `Since _, `Over -> Step_waiting
                | `Since since, `Going -> Step_running { since }
                | `Took seconds, _ -> Step_finished { seconds });
            }
          in
          let states = match turn with `Going -> [ Says ] | `Over -> [ Says; Answers ] in
          Option.fold ~none:false
            ~some:(fun (view : chat_thread) -> List.filter_map (function Chat_plan { steps } -> Some steps | _ -> None) view.entries = [ List.mapi expected titles ])
            (Chats.shown (Chats.of_events events [ thread_of ~reply_to:(ulid 2) 0 states ]) (Thread_session { conversation })));
      Test.make ~name:"chats: pending and dispatching messages stay in submission order until delivery settles" ~count
        Gen.(list_size (int_range 0 12) (oneof_list [ "One"; "Two"; "Three" ]))
        (fun texts ->
          let chat = Protocol.Goal_session { goal = goal 0 } in
          let by : Protocol.steerer = { person = "ada"; name = "Ada" } in
          let logged seq body : Protocol.event = { seq; ts = 2000. +. float_of_int seq; session = Session_id "s"; body } in
          let messages = List.mapi (fun index text -> logged (index + 1) (Chat_queued { chat; by; text; attachments = None; before = None })) texts in
          let later seq body = logged (List.length texts + seq) body in
          let started = later 1 (Chat_queue_started { number = 1 }) in
          let finished = later 2 (Chat_queue_finished { number = 1; failure = None; withdrawn = None }) in
          let shown messages =
            let events = logged 0 (Goal_created { goal = goal 0; text = "A chat" }) :: messages in
            Option.bind (Chats.shown (Chats.of_events events []) chat) (fun (thread : Protocol.chat_thread) -> thread.queued)
            |> Option.value ~default:[]
            |> List.map (fun (entry : Protocol.queued_chat_message) -> entry.text)
          in
          let rest = match texts with [] -> [] | _ :: rest -> rest in
          shown messages = texts && shown (messages @ [ started ]) = texts && shown (messages @ [ started; finished ]) = rest);
      Test.make ~name:"chats: Move up, Send now and Remove keep every other queued message exactly once, with its author" ~count
        Gen.(
          pair
            (list_size (int_range 1 10) (pair (int_range 0 1) (oneof_list [ "ada"; "bo" ])))
            (list_size (int_range 0 16) (pair (int_range 0 2) (int_range 1 40))))
        (fun (queued, changes) ->
          let chats = [| Protocol.Goal_session { goal = goal 0 }; Protocol.Goal_session { goal = goal 1 } |] in
          let steerer person : Protocol.steerer = { person; name = String.capitalize_ascii person } in
          let logged seq body : Protocol.event = { seq; ts = 2000. +. float_of_int seq; session = Session_id "s"; body } in
          let made = List.mapi (fun index (chat, person) -> (chats.(chat), steerer person, string_of_int (index + 1))) queued in
          let opening = [ logged 0 (Goal_created { goal = goal 0; text = "A" }); logged 0 (Goal_created { goal = goal 1; text = "B" }) ] in
          let messages = List.mapi (fun index (chat, by, text) -> logged (index + 1) (Chat_queued { chat; by; text; attachments = None; before = None })) made in
          let by = steerer "cy" in
          let events, gone =
            List.fold_left
              (fun (events, gone) (kind, number) ->
                let now = Chats.Delivery.of_events events in
                let seq = List.length events + 1 in
                let appended bodies = events @ List.mapi (fun at body -> logged (seq + at) body) bodies in
                let text = Option.map (fun (item : Chats.Delivery.message) -> item.text) (List.find_opt (fun (item : Chats.Delivery.message) -> item.number = number && item.phase = Pending) now) in
                match kind with
                | 0 -> (Option.fold ~none:events ~some:appended (Chats.Delivery.raising ~by number now), gone)
                | 1 -> (Option.fold ~none:events ~some:appended (Chats.Delivery.removing ~by number now), Option.to_list text @ gone)
                | _ ->
                    ( Option.fold ~none:events
                        ~some:(fun _ -> appended [ Chat_queue_started { number }; Chat_queue_finished { number; failure = None; withdrawn = None } ])
                        text,
                      Option.to_list text @ gone ))
              (opening @ messages, []) changes
          in
          let t = Chats.of_events events [] in
          let shown chat =
            Option.value ~default:[] (Option.bind (Chats.shown t chat) (fun (thread : Protocol.chat_thread) -> thread.queued))
            |> List.map (fun (entry : Protocol.queued_chat_message) -> (chat, entry.by, entry.text))
          in
          List.sort compare (List.concat_map shown (Array.to_list chats))
          = List.sort compare (List.filter (fun (_, _, text) -> not (List.mem text gone)) made));
      Test.make ~name:"chats: Move up swaps a queued message with the one above it in its chat and moves nothing else" ~count
        Gen.(pair (list_size (int_range 1 8) (pair (int_range 0 1) (oneof_list [ "ada"; "bo" ]))) (int_range 1 8))
        (fun (chats, number) ->
          let sessions = [| Protocol.Goal_session { goal = goal 0 }; Protocol.Goal_session { goal = goal 1 } |] in
          let logged seq body : Protocol.event = { seq; ts = 2000. +. float_of_int seq; session = Session_id "s"; body } in
          let opening = [ logged 0 (Goal_created { goal = goal 0; text = "A" }); logged 0 (Goal_created { goal = goal 1; text = "B" }) ] in
          let messages =
            List.mapi
              (fun index (chat, person) ->
                logged (index + 1) (Chat_queued { chat = sessions.(chat); by = { person; name = person }; text = string_of_int (index + 1); attachments = None; before = None }))
              chats
          in
          let order events chat =
            Option.value ~default:[] (Option.bind (Chats.shown (Chats.of_events events []) chat) (fun (thread : Protocol.chat_thread) -> thread.queued))
            |> List.map (fun (entry : Protocol.queued_chat_message) -> (entry.text, entry.by))
          in
          let raised =
            Option.fold ~none:(opening @ messages)
              ~some:(fun bodies -> opening @ messages @ List.mapi (fun at body -> logged (100 + at) body) bodies)
              (Chats.Delivery.raising ~by:{ person = "cy"; name = "Cy" } number (Chats.Delivery.of_events (opening @ messages)))
          in
          Array.for_all
            (fun chat ->
              let rec swapped = function
                | above :: (moving, by) :: rest when moving = string_of_int number -> (moving, by) :: above :: rest
                | first :: rest -> first :: swapped rest
                | [] -> []
              in
              order raised chat = swapped (order (opening @ messages) chat))
            sessions);
      Test.make ~name:"chats: a chat moves into a project only when its one goal, its first words, opened it; a question never moves it" ~count ~print scenario
        (fun ((spoken, ops) as scenario) ->
          let threads, events = chats scenario in
          let t = Chats.of_events events threads in
          let opening = List.exists (function Open_project _ -> true | _ -> false) ops in
          List.for_all
            (fun g ->
              match Chats.opened t (goal g) with
              | None -> true
              | Some (conversation, folder) ->
                  opening && folder = "/w/sqlgg"
                  && List.exists (function End (ended, _) -> ended = g | _ -> false) ops
                  && List.exists (fun (n, said) -> thread n = conversation && List.length (List.filter (function Says -> true | Answers | Fails -> false) said) <= 1) (List.mapi (fun n said -> (n, said)) spoken))
            [ 0; 1; 2; 3 ]);
      Test.make ~name:"chats: a planner that answers without a plan is shown in its own words, never as a failure" ~count
        Gen.(pair (int_range 0 1000) (string_size ~gen:printable (int_range 1 80)))
        (fun (g, words) ->
          let events =
            events [ Create g; Spawn (g, g); Finish g; End (g, Plan_unanswered { said = words }) ]
            |> List.map (fun (event : Protocol.event) ->
                   match event.body with
                   | Agent_spawned spawned ->
                       { event with body = Agent_spawned { spawned with task = Plan.Task.planner.brief; title = Some Plan.Task.planner.title } }
                   | _ -> event)
          in
          match Chats.shown (Chats.of_events events []) (Goal_session { goal = goal g }) with
          | Some { entries = [ Chat_said _; Chat_answered { text; _ } ]; _ } -> String.equal text words
          | _ -> false);
      Test.make ~name:"chats: a goal stopped by a missing toolchain says why, with the remedy" ~count
        Gen.(pair (int_range 0 1000) (list_size (int_range 1 4) (string_size ~gen:(char_range 'a' 'z') (int_range 1 12))))
        (fun (g, missing) ->
          let events = events [ Create g; End (g, Toolchain_missing { switch = "default"; missing }) ] in
          match Chats.shown (Chats.of_events events []) (Goal_session { goal = goal g }) with
          | Some { entries = [ Chat_said _; Chat_failed_reply { report = Some report; _ } ]; _ } ->
              String.equal report (Toolchain.remedy ~switch:"default" missing)
          | _ -> false);
      Test.make ~name:"chats: a widget keeps its title and its module ID independently, and with no title of its own it is called by its name in words" ~count
        Gen.(option (oneof_list [ "Weather forecast"; "Today's weather"; "Forecast: seven days" ]))
        (fun title ->
          let widget = Protocol.Widget_id "WeatherForecast" in
          let source = Option.map (Printf.sprintf "module WeatherForecast exposing (main)\n\n{-| Display title: %s -}\n\nmain = 1") title in
          let events =
            events [ Create 0 ]
            @ [ { Protocol.seq = 1; ts = 2001.; session = Session_id "s"; body = Widget_made { goal = goal 0; widget; path = "WeatherForecast.elm"; previous = None; source; config = None } } ]
          in
          match Chats.shown (Chats.of_events events []) (Goal_session { goal = goal 0 }) with
          | Some { entries = [ Chat_said _; Chat_made made ]; _ } -> made.widget = widget && made.title = Some (Option.value ~default:"Weather forecast" title)
          | _ -> false);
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
              let answer seq : Protocol.event = { seq; ts = 9000. +. float_of_int seq; session = Session_id "s"; body = Decision_answered { decision; choice = "yes"; by = None } } in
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
      Test.make ~name:"chats: following up a chat of its own brings it to the top of the list" ~count ~print:(fun (scenario, g) -> Printf.sprintf "%s, then goal %d followed" (print scenario) g)
        Gen.(pair scenario (int_range 0 3))
        (fun ((spoken, ops), g) ->
          let threads, events = chats (spoken, ops) in
          let followed : Protocol.event =
            { seq = List.length events; ts = 9999.; session = Session_id "s"; body = Goal_followed { goal = goal g; turn = 1; text = "again"; target = To_goal; by = None; comment = None } }
          in
          let rows = Chats.rows (Chats.of_events (events @ [ followed ]) threads) in
          let mine = Protocol.Goal_session { goal = goal g } in
          (not (List.exists (fun (row : Protocol.chat_row) -> row.session = mine) rows))
          || match rows with first :: _ -> first.session = mine | [] -> false);
      Test.make ~name:"chats: what still runs in a chat is its goals not yet ended and, in a thread, its questions not yet answered" ~count ~print scenario
        (fun scenario ->
          let threads, events = chats scenario in
          let t = Chats.of_events events threads in
          let goals, questions =
            List.fold_left
              (fun (goals, questions) (e : Protocol.event) ->
                let course id going = List.map (fun (known, owner, course) -> if known = id then (known, owner, going) else (known, owner, course)) goals in
                match e.body with
                | Goal_created { goal = id; _ } when not (List.exists (fun (known, _, _) -> known = id) goals) -> (goals @ [ (id, None, `Going) ], questions)
                | Goal_contexted { goal = id; items } ->
                    let source = List.find_map (fun (item : Protocol.context_item) -> match item.source with Of_conversation { conversation } -> Some conversation | _ -> None) items in
                    (List.map (fun (known, owner, course) -> if known = id && owner = None then (known, source, course) else (known, owner, course)) goals, questions)
                | Goal_ended { goal = id; _ } -> (course id `Ended, questions)
                | Goal_followed { goal = id; _ } -> (course id `Going, questions)
                | Question_asked { question; conversation; _ } -> (goals, questions @ [ (question, conversation, `Pending) ])
                | Question_answered { question; _ } | Question_failed { question; _ } ->
                    (goals, List.map (fun (asked, conversation, answering) -> if asked = question then (asked, conversation, `Settled) else (asked, conversation, answering)) questions)
                | _ -> (goals, questions))
              ([], []) events
          in
          let going held = List.filter_map (fun (id, owner, course) -> match course with `Going when held id owner -> Some (Chats.Goal id) | `Going | `Ended -> None) goals in
          List.for_all
            (fun n ->
              Chats.working t (Thread_session { conversation = thread n })
              = going (fun _ owner -> owner = Some (thread n))
                @ List.filter_map (fun (asked, conversation, answering) -> match answering with `Pending when conversation = Some (thread n) -> Some (Chats.Question asked) | `Pending | `Settled -> None) questions)
            [ 0; 1; 2; 3 ]
          && List.for_all (fun g -> Chats.working t (Goal_session { goal = goal g }) = going (fun id _ -> id = goal g)) [ 0; 1; 2; 3 ]);
      Test.make ~name:"chats: the first queued message cannot move up, and one already being sent can neither move nor be removed" ~count:1 Gen.unit (fun () ->
          let by = { Protocol.person = "p1"; name = "Ada" } and chat = Protocol.Goal_session { goal = goal 0 } in
          let at seq body : Protocol.event = { seq; ts = float_of_int seq; session = Session_id "s"; body } in
          let queued words = Protocol.Chat_queued { chat; by; text = words; attachments = None; before = None } in
          let items = Chats.Delivery.of_events [ at 1 (queued "first"); at 2 (queued "second"); at 3 (queued "third"); at 4 (Chat_queue_started { number = 2 }) ] in
          Chats.Delivery.raising ~by 1 items = None
          && Chats.Delivery.raising ~by 2 items = None
          && Chats.Delivery.removing ~by 2 items = None
          && Option.is_some (Chats.Delivery.raising ~by 3 items)
          && Chats.Delivery.removing ~by 9 items = None);
      Test.make ~name:"chats: an empty log lists no chats, and words to an unknown thread go to one model turn" ~count:1 Gen.unit (fun () ->
          let t = Chats.of_events [] [] in
          Chats.rows t = [] && Chats.destination t (thread 0) = Answer && Chats.continued t (thread 0) = None && Chats.working t (Thread_session { conversation = thread 0 }) = []);
      Test.make ~name:"chats: a deleted, hidden or archived chat never comes back, nor do its goals" ~count
        ~print:(fun (chat, _) -> print chat)
        Gen.(pair scenario (list_size (pure 3) (list_size (int_range 0 2) (oneof_list Chat.Event.[ Pin Pinned; Shelf Archived; Shelf Active; Deleted; Hidden ]))))
        (fun (((spoken, _) as chat), put) ->
          let threads, events = chats chat in
          let away = List.mapi (fun at said -> thread_of ~put:(List.nth put at) at said) spoken in
          let sessions threads = List.sort compare (List.map (fun (row : Protocol.chat_row) -> row.session) (Chats.rows (Chats.of_events events threads))) in
          let left =
            List.filter_map
              (fun (c : Chat.Conversation.t) ->
                match (c.fate, c.shelf) with
                | Live, Active -> None
                | (Live | Deleted | Hidden), (Active | Archived) ->
                    Some (Protocol.Thread_session { conversation = Conversation_id (Chat.Ulid.to_string c.id) }))
              away
          in
          sessions away = List.filter (fun session -> not (List.mem session left)) (sessions threads));
      Test.make ~name:"chats: a thread with nothing in the log stands by its last turn" ~count ~print scenario (fun (spoken, _) ->
          let rows = Chats.rows (Chats.of_events [] (List.mapi thread_of spoken)) in
          List.for_all
            (fun (n, said) ->
              let expected : Protocol.chat_state =
                match List.rev said with Answers :: _ -> Chat_done | Fails :: _ -> Chat_failed | Says :: _ | [] -> Chat_idle
              in
              let last_model =
                List.fold_left (fun latest (at, said) -> match said with Answers -> Some ("model-" ^ string_of_int at) | Says | Fails -> latest) None
                  (List.mapi (fun at said -> (at, said)) said)
              in
              List.exists
                (fun (row : Protocol.chat_row) -> row.session = Thread_session { conversation = thread n } && row.state = expected && row.last_model = last_model)
                rows)
            (List.mapi (fun n said -> (n, said)) spoken));
      Test.make ~name:"chats: a later critic and a rewound turn leave the previous answer's model" ~count Gen.(pair nat_small nat_small)
        (fun (g, a) ->
          let model agent name step : Protocol.body =
            Budget_tick { agent; input_tokens = 1; output_tokens = 1; counted = None; cached_tokens = None; written_tokens = None; model = Some name; step = Some step; over = None }
          in
          let next = agent (a + 1) in
          let rest = [ model (agent a) "claude-sonnet" Maker_turn; model (agent a) "codex" Critic_turn;
                       Protocol.Goal_followed { goal = goal g; turn = 1; text = "again"; target = To_goal; by = None; comment = None };
                       Agent_spawned { agent = next; goal = goal g; parent = None; task = "follow"; title = None; role = None };
                       model next "codex" Maker_turn; Goal_rewound { goal = goal g; turn = 1 } ] in
          let extra = List.mapi (fun index body -> ({ seq = index + 2; ts = 2002. +. float_of_int index; session = Session_id "s"; body } : Protocol.event)) rest in
          let rows = Chats.rows (Chats.of_events (events [ Create g; Spawn (a, g) ] @ extra) []) in
          List.map (fun (row : Protocol.chat_row) -> row.last_model) rows = [ Some "claude-sonnet" ]);
      Test.make ~name:"chats: a chat's thread agrees with its row" ~count ~print scenario (fun scenario ->
          let threads, events = chats scenario in
          let t = Chats.of_events events threads in
          List.for_all
            (fun (row : Protocol.chat_row) ->
              Option.fold ~none:false ~some:(fun (shown : Protocol.chat_thread) -> shown.state = row.state && shown.title = row.title) (Chats.shown t row.session))
            (Chats.rows t));
      Test.make ~name:"chats: an Ask answer offers Do it exactly when its words read as a question only in a thread, under the last answer, until a goal of the thread starts" ~count
        Gen.(
          triple
            (oneof_list [ "Make the build faster?"; "Add a TS generator?"; "Why is the build slow?"; "can you add tests?"; "Add tests"; "what does it do"; "Долго добавить поддержку TS?" ])
            (oneof_list [ `Last; `Followed ])
            (oneof_list [ `Started; `Not_started ]))
        (fun (asked, place, goal_started) ->
          let author = Chat.Author.person ~key:"checkout:p1" ~name:"Ada" ~colour:"purple" in
          let event ?(author = author) at change : Chat.Event.t =
            { id = ulid (at + 1); conversation = ulid 0; stamp = Chat.Stamp.next Chat.Stamp.zero ~now:(1_000_000 + at); author; change }
          in
          let answer at = event ~author:(Chat.Author.assistant ~model:"m") at (Turn { turn = Answered { reply_to = ulid at; text = "because"; sources = []; tokens = 1 }; quoted = None }) in
          let said at text = event at (Turn { turn = Said { text; context = [] }; quoted = None }) in
          let turns = [ said 1 asked; answer 2 ] @ match place with `Last -> [] | `Followed -> [ said 3 "thanks"; answer 4 ] in
          let asking = Chat.Conversation.of_events (event 0 (Titled "Asked")) turns in
          let log = match goal_started with `Started -> events [ Create 0; Context (0, 0) ] | `Not_started -> [] in
          let doubtful = match (Sessions.Words.read ~scope:Conversation asked, Sessions.Words.read asked) with Question _, Follow _ -> [ asked ] | _ -> [] in
          let expected = match (place, goal_started) with `Last, `Not_started -> doubtful | (`Last | `Followed), _ -> [] in
          Option.fold ~none:false
            ~some:(fun (shown : Protocol.chat_thread) ->
              List.filter_map (function Protocol.Chat_offered { text } -> Some text | _ -> None) shown.entries = expected)
            (Chats.shown (Chats.of_events log [ asking ]) (Thread_session { conversation = thread 0 })));
      Test.make ~name:"chats: a turn stopped by its budget is told as not answered only when no work of the chat took its words" ~count
        Gen.(pair (oneof_list [ `Handed_over; `Handed_over_and_continued; `Kept ]) (oneof_list Protocol.[ Budget_spent; Person_stopped; Core_restarted ]))
        (fun (work, cause) ->
          let author = Chat.Author.person ~key:"checkout:p1" ~name:"Ada" ~colour:"purple" in
          let event at change : Chat.Event.t =
            { id = ulid (at + 1); conversation = ulid 0; stamp = Chat.Stamp.next Chat.Stamp.zero ~now:(1_000_000 + at); author; change }
          in
          let asking =
            Chat.Conversation.of_events (event 0 (Titled "Asked"))
              [
                event 1 (Turn { turn = Said { text = "goal 0"; context = [] }; quoted = None });
                event 2 (Turn { turn = Unanswered { reply_to = ulid 2; fault = Ask_stopped { cause } }; quoted = None });
              ]
          in
          let paused = events [ Create 0; Context (0, 0); End (0, Over_budget { spent = 2; budget = 1; over = None }) ] in
          let log =
            match work with
            | `Kept -> []
            | `Handed_over -> paused
            | `Handed_over_and_continued -> paused @ [ { Protocol.seq = 9; ts = 2009.; session = Session_id "s"; body = Goal_budget_raised { goal = goal 0; previous = 1; budget = 4; by = "Ada" } } ]
          in
          Option.fold ~none:false
            ~some:(fun (shown : Protocol.chat_thread) ->
              let count matches = List.length (List.filter matches shown.entries) in
              count (function Protocol.Chat_unanswered _ -> true | _ -> false)
              = (match (work, cause) with (`Handed_over | `Handed_over_and_continued), Budget_spent -> 0 | _ -> 1)
              && count (function Protocol.Chat_paused _ -> true | _ -> false) = (match work with `Handed_over -> 1 | `Handed_over_and_continued | `Kept -> 0))
            (Chats.shown (Chats.of_events log [ asking ]) (Thread_session { conversation = thread 0 })));
      Test.make ~name:"chats: some of the words above read as doubtful asks" ~count:1 Gen.unit (fun () ->
          List.exists
            (fun asked -> match (Sessions.Words.read ~scope:Conversation asked, Sessions.Words.read asked) with Question _, Follow _ -> true | _ -> false)
            [ "Make the build faster?"; "Add a TS generator?" ]);
      Test.make ~name:"chats: an Ask thread shows the files its question read, in the order read, as Read lines under the person's words" ~count
        Gen.(pair (list_size (int_range 0 5) (list_size (int_range 1 3) (oneof_list [ "README.md"; "src/main.ml"; "docs/home.md" ]))) (oneof_list [ `Answering; `Answered ]))
        (fun (reads, answering) ->
          let question = Protocol.Question_id "q1" in
          let logged seq body : Protocol.event = { seq; ts = 2000. +. float_of_int seq; session = Session_id "s"; body } in
          let log =
            logged 0 (Protocol.Question_asked { question; text = "why?"; items = []; conversation = Some (thread 0); turn = Some (Chat.Ulid.to_string (ulid 2)) })
            :: List.mapi (fun at read -> logged (at + 1) (Protocol.Question_touched { question; read })) reads
            @ match answering with `Answered -> [ logged 99 (Question_answered { question; answer = "because"; sources = []; tokens = 1; cost_usd = None }) ] | `Answering -> []
          in
          let expected =
            Protocol.Chat_said { text = "why?"; attachments = None; by = Some { person = "checkout:p1"; name = "Ada" } }
            :: List.map (fun path -> Protocol.Chat_acted { action = Action_read { path; lines = None } }) (List.concat reads)
          in
          Option.fold ~none:false
            ~some:(fun (shown : Protocol.chat_thread) -> shown.entries = expected)
            (Chats.shown (Chats.of_events log [ thread_of 0 [ Says ] ]) (Thread_session { conversation = thread 0 })));
      Test.make ~name:"chats: an agent's actions show once each, in order, after the person's words" ~count
        Gen.(pair (int_range 0 30) (list_size (int_range 0 12) action))
        (fun (g, actions) ->
          let base = events [ Create g; Spawn (g, g) ] in
          let acted = List.mapi (fun index action : Protocol.event -> { seq = 10 + index; ts = 3000. +. float_of_int index; session = Session_id "s"; body = Agent_acted { agent = agent g; action } }) actions in
          match Chats.shown (Chats.of_events (base @ acted) []) (Goal_session { goal = goal g }) with
          | Some { entries = Chat_said _ :: rest; _ } -> acted_entries rest = actions
          | Some _ | None -> false);
      Test.make ~name:"chats: files attached to the first words stay with them" ~count
        Gen.(pair (int_range 0 30) (list_size (int_range 0 4) (oneof_list [ "a.png"; "b.txt"; "c.webm" ])))
        (fun (g, names) ->
          let attachments = List.mapi (fun index name : Protocol.chat_attachment -> { file = Printf.sprintf "%064d.png" index; name; media = "image/png"; item = None }) names in
          let items = List.map (fun ({ file; name; media; item } : Protocol.chat_attachment) : Protocol.context_item -> { source = Of_attachment { file; name; media; item }; fit = Whole; bytes = 1 }) attachments in
          let log = events [ Create g ] @ [ { Protocol.seq = 5; ts = 2005.; session = Session_id "s"; body = Goal_contexted { goal = goal g; items } } ] in
          match Chats.shown (Chats.of_events log []) (Goal_session { goal = goal g }) with
          | Some { entries = Chat_said { attachments = shown; _ } :: _; _ } -> shown = (match attachments with [] -> None | _ -> Some attachments)
          | Some _ | None -> false);
      Test.make ~name:"chats: each answer shows under the words it replies to, and the next words after it, whatever order the answers came in, with how long it took" ~count
        Gen.(list_size (int_range 1 4) (int_range 0 10))
        (fun delays ->
          let author = Chat.Author.person ~key:"checkout:p1" ~name:"Ada" ~colour:"purple" in
          let event ?(author = author) id ms change : Chat.Event.t =
            { id = ulid id; conversation = ulid 0; stamp = Chat.Stamp.next Chat.Stamp.zero ~now:(1_000_000 + ms); author; change }
          in
          let turns =
            List.concat
              (List.mapi
                 (fun index delay ->
                   [
                     event (1 + (2 * index)) (index * 30) (Turn { turn = Said { text = Printf.sprintf "words %d" index; context = [] }; quoted = None });
                     event ~author:(Chat.Author.assistant ~model:"m")
                       (2 + (2 * index))
                       ((index * 31) + 1 + (10 * delay))
                       (Turn { turn = Answered { reply_to = ulid (1 + (2 * index)); text = Printf.sprintf "answer %d" index; sources = []; tokens = 1 }; quoted = None });
                   ])
                 delays)
          in
          let arrived = List.stable_sort (fun (one : Chat.Event.t) (other : Chat.Event.t) -> Chat.Stamp.compare one.stamp other.stamp) turns in
          let expected =
            List.concat
              (List.mapi
                 (fun index delay ->
                   [
                     Protocol.Chat_said { text = Printf.sprintf "words %d" index; attachments = None; by = Some { person = "checkout:p1"; name = "Ada" } };
                     Chat_answered { text = Printf.sprintf "answer %d" index; worked = Some (float_of_int (index + 1 + (10 * delay))) };
                   ])
                 delays)
          in
          Option.fold ~none:false
            ~some:(fun (shown : Protocol.chat_thread) ->
              let whole = function
                | Protocol.Chat_answered { text; worked } -> Protocol.Chat_answered { text; worked = Option.map (fun seconds -> Float.round (seconds *. 1000.)) worked }
                | entry -> entry
              in
              List.map whole shown.entries = expected)
            (Chats.shown (Chats.of_events [] [ Chat.Conversation.of_events (event 0 0 (Titled "Asked")) arrived ]) (Thread_session { conversation = thread 0 })));
      Test.make ~name:"chats: a question's actions show after the words that asked it" ~count
        Gen.(list_size (int_range 0 8) action)
        (fun actions ->
          let said = thread_of 0 [ Says ] in
          let turn = Option.map (fun (first : Chat.Conversation.turn) -> Chat.Ulid.to_string first.id) (List.nth_opt said.turns 0) in
          let asked : Protocol.event = { seq = 1; ts = 1.; session = Session_id "s"; body = Question_asked { question = Question_id "q1"; text = "why?"; items = []; conversation = Some (thread 0); turn } } in
          let acted = List.mapi (fun index action : Protocol.event -> { seq = 2 + index; ts = 2. +. float_of_int index; session = Session_id "s"; body = Question_acted { question = Question_id "q1"; action } }) actions in
          match Chats.shown (Chats.of_events (asked :: acted) [ said ]) (Thread_session { conversation = thread 0 }) with
          | Some { entries = Chat_said _ :: rest; _ } -> acted_entries rest = actions
          | Some _ | None -> false);
      Test.make ~name:"chats: a moved thread's ended work tells words the thread holds as the turn that said them, so its answers reply to a turn"
        ~count
        Gen.(pair (list_size (int_range 0 4) (oneof_list [ Says; Answers; Fails ])) (list_size (int_range 0 4) (oneof_list [ "why?"; "open sqlgg project" ])))
        (fun (spoken, goals) ->
          let said = thread_of 0 spoken in
          let log =
            List.concat
              (List.mapi
                 (fun g words ->
                   let at seq body : Protocol.event = { seq = (g * 3) + seq; ts = 2000. +. float_of_int ((g * 3) + seq); session = Session_id "s"; body } in
                   [
                     at 0 (Protocol.Goal_created { goal = goal g; text = words });
                     at 1 (Goal_contexted { goal = goal g; items = [ { source = Of_conversation { conversation = thread 0 }; fit = Whole; bytes = 1 } ] });
                     at 2 (Goal_ended { goal = goal g; ending = No_work { reason = "done" } });
                   ])
                 goals)
          in
          let holds text = List.exists (fun (turn : Chat.Conversation.turn) -> match turn.turn with Said { text = held; _ } -> held = text | _ -> false) said.turns in
          let told = Chats.told (Chats.of_events log [ said ]) (thread 0) in
          List.length told = List.length goals
          && List.for_all2
               (fun words (told : Chats.told) ->
                 match told with
                 | Told_said id -> List.exists (fun (turn : Chat.Conversation.turn) -> match turn.turn with Said { text; _ } -> turn.id = id && text = words | _ -> false) said.turns
                 | Told_words text -> text = words && not (holds words)
                 | Told_acted _ | Told_answer _ -> false)
               goals told);
      Test.make ~name:"chats: a moved thread written the old way, answers replying to the conversation and not a turn, shows every word and answer once, in order"
        ~count
        Gen.(list_size (int_range 0 10) (oneof_weighted [ (1, return `Said); (2, return `Answer); (2, return `Old_answer) ]))
        (fun lines ->
          let author = Chat.Author.person ~key:"checkout:p1" ~name:"Ada" ~colour:"purple" in
          let event ?(author = author) at change : Chat.Event.t =
            { id = ulid (at + 1); conversation = ulid 0; stamp = Chat.Stamp.next Chat.Stamp.zero ~now:(1_000_000 + (at * 10)); author; change }
          in
          let assistant = Chat.Author.assistant ~model:"TeaIDE" in
          let _, turns, written =
            List.fold_left
              (fun (asked, turns, written) (at, line) ->
                let text = Printf.sprintf "line %d" at in
                match line with
                | `Said -> (ulid (at + 1), turns @ [ event at (Turn { turn = Said { text; context = [] }; quoted = None }) ], written @ [ `Said text ])
                | `Answer -> (asked, turns @ [ event ~author:assistant at (Turn { turn = Answered { reply_to = asked; text; sources = []; tokens = 0 }; quoted = None }) ], written @ [ `Answered text ])
                | `Old_answer ->
                    (asked, turns @ [ event ~author:assistant at (Turn { turn = Answered { reply_to = ulid 0; text; sources = []; tokens = 0 }; quoted = None }) ], written @ [ `Answered text ]))
              (ulid 1, [], [])
              (List.mapi (fun at line -> (at + 1, line)) (`Said :: lines))
          in
          let moved = event (List.length lines + 2) (Turn { turn = Moved { into = "sqlgg"; kind = General_project; by = Moved_by_model }; quoted = None }) in
          let journal = Chat.Conversation.of_events (event 0 (Titled "Open sqlgg")) (turns @ [ moved ]) in
          Option.fold ~none:false
            ~some:(fun (shown : Protocol.chat_thread) ->
              (List.filter_map (function Protocol.Chat_said { text; _ } -> Some (`Said text) | Chat_answered { text; _ } -> Some (`Answered text) | _ -> None) shown.entries = written
              && List.exists (function Protocol.Chat_moved_line _ -> true | _ -> false) shown.entries)
              || Test.fail_reportf "shown %s" (String.concat " | " (List.map (fun entry -> Yojson.Basic.to_string (Protocol.chat_entry_to_json entry)) shown.entries)))
            (Chats.shown (Chats.of_events [] [ journal ]) (Thread_session { conversation = thread 0 })));
      Test.make ~name:"chats: a journal a 0.1.1 move wrote, its answers replying to the conversation, still shows every line, in order" ~count:1 Gen.unit (fun () ->
          let home = Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "pbt-moved-%d" (Unix.getpid ())) in
          let folder = Filename.concat (Filename.concat home ".teaide") "chat" in
          List.iter (fun dir -> if not (Sys.file_exists dir) then Sys.mkdir dir 0o700) [ home; Filename.concat home ".teaide"; folder ];
          Out_channel.with_open_bin (Filename.concat folder "journal.jsonl") (fun channel -> output_string channel (In_channel.with_open_bin "moved-0.1.1.jsonl" In_channel.input_all));
          let rec removed path =
            if Sys.is_directory path then begin
              Array.iter (fun name -> removed (Filename.concat path name)) (Sys.readdir path);
              Sys.rmdir path
            end
            else Sys.remove path
          in
          Fun.protect ~finally:(fun () -> removed home) @@ fun () ->
          match Chat.Store.open_ ~home with
          | Error _ -> Test.fail_reportf "the journal does not open"
          | Ok store -> (
              let conversations = Chat.Ledger.conversations (Chat.Store.ledger store) in
              let shown =
                Option.bind (List.nth_opt conversations 0) (fun (c : Chat.Conversation.t) ->
                    Chats.shown (Chats.of_events [] conversations) (Thread_session { conversation = Protocol.Conversation_id (Chat.Ulid.to_string c.id) }))
              in
              let lines =
                Option.fold ~none:[]
                  ~some:(fun (shown : Protocol.chat_thread) ->
                    List.filter_map
                      (function
                        | Protocol.Chat_said { text; _ } | Chat_answered { text; _ } -> Some text
                        | Chat_acted { action = Action_opened { folder } } -> Some ("opened " ^ folder)
                        | Chat_moved_line { into; _ } -> Some ("moved to " ^ into)
                        | _ -> None)
                      shown.entries)
                  shown
              in
              lines = [ "open sqlgg project"; "On it."; "Looking for sqlgg."; "opened /w/Work/sqlgg"; "sqlgg is open."; "moved to sqlgg" ]
              || Test.fail_reportf "shown: %s" (String.concat " | " lines)));
      Test.make ~name:"chats: a thread's later words go to its work while it runs, else to one model turn, whatever they say; the same work goes on unless the person stopped it"
        ~count
        Gen.(
          pair
            (list_size (int_range 0 6) (pair (option (oneof_list endings)) (oneof_list [ `Here; `Elsewhere ])))
            (oneof_list [ "Keep the queue scenario compact."; "why is it red?"; "открой destination поект"; "Напиши три абзаца о том, как варить яйца" ]))
        (fun (history, words) ->
          let log =
            List.concat
              (List.mapi
                 (fun g (ending, owner) ->
                   let at seq body : Protocol.event = { seq = (g * 3) + seq; ts = 2000. +. float_of_int ((g * 3) + seq); session = Session_id "s"; body } in
                   let owned = thread (match owner with `Here -> 0 | `Elsewhere -> 1) in
                   [ at 0 (Protocol.Goal_created { goal = goal g; text = words });
                     at 1 (Goal_contexted { goal = goal g; items = [ { source = Of_conversation { conversation = owned }; fit = Whole; bytes = 1 } ] }) ]
                   @ Option.fold ~none:[] ~some:(fun ending -> [ at 2 (Goal_ended { goal = goal g; ending }) ]) ending)
                 history)
          in
          let last = List.find_map (fun (g, (ending, owner)) -> match owner with `Here -> Some (goal g, ending) | `Elsewhere -> None) (List.rev (List.mapi (fun g step -> (g, step)) history)) in
          let t = Chats.of_events log [] in
          Chats.destination t (thread 0) = (match last with Some (g, None) -> Steer g | Some (_, Some _) | None -> Answer)
          && Chats.continued t (thread 0) = (match last with Some (_, Some Protocol.Stopped) | None -> None | Some (g, _) -> Some g));
      Test.make ~name:"chats: an answered question stays in the thread with the line it ran, right before the person's answer"
        ~count:(Pbt.count 200)
        Gen.(
          pair (option (string_size ~gen:(oneof_list [ 'l'; 's'; ' '; '*'; '$'; ';'; '`' ]) (int_range 1 20)))
          @@ quad (int_range 0 3)
            (string_size ~gen:(oneof_list [ 'w'; 'h'; 'e'; 'r'; ' '; '?' ]) (int_range 1 30))
            (list_size (int_range 0 3) (string_size ~gen:(oneof_list [ 'a'; 'b' ]) (int_range 1 4)))
            (pair (string_size ~gen:(oneof_list [ 'x'; 'y'; ' ' ]) (int_range 1 12)) (int_range 0 3)))
        (fun (command, (g, question, options, (choice, steps))) ->
          let at seq body : Protocol.event = { seq; ts = 5000. +. float_of_int seq; session = Session_id "s"; body } in
          let decision = Protocol.Decision_id "d1" in
          let asked =
            [ Protocol.Goal_created { goal = goal g; text = "open hidden project" }; Agent_spawned { agent = agent 1; goal = goal g; parent = None; task = "t"; title = None; role = None } ]
            @ List.init steps (fun step -> Protocol.Agent_step { agent = agent 1; step; description = "looking" })
            @ [ Decision_asked { decision; agent = agent 1; question; options; elsewhere = None; command } ]
          in
          let entries body = Option.fold ~none:[] ~some:(fun (shown : Protocol.chat_thread) -> shown.entries) (Chats.shown (Chats.of_events (List.mapi at body) []) (Goal_session { goal = goal g })) in
          let rec adjacent = function
            | Protocol.Chat_asked { question = kept; command = shown } :: Chat_said { text = said; _ } :: _ when kept = question && shown = command && said = choice -> true
            | _ :: rest -> adjacent rest
            | [] -> false
          in
          (not (List.mem (Protocol.Chat_asked { question; command }) (entries asked)))
          && adjacent (entries (asked @ [ Decision_answered { decision; choice; by = None } ])));
      Test.make ~name:"chats: every step an agent records shows once, in order: in the work activity, or as the live line while it is the newest"
        ~count:(Pbt.count 300)
        Gen.(pair (list_size (int_range 0 12) (oneof_weighted [ (3, return `Step); (1, map (fun action -> `Acted action) action) ])) (oneof_list [ `Working; `Ended ]))
        (fun (happened, course) ->
          let at seq body : Protocol.event = { seq; ts = 7000. +. float_of_int seq; session = Session_id "s"; body } in
          let body =
            [ Protocol.Goal_created { goal = goal 0; text = "a dictaphone widget" }; Agent_spawned { agent = agent 1; goal = goal 0; parent = None; task = "t"; title = None; role = None } ]
            @ List.mapi
                (fun index -> function
                  | `Step -> Protocol.Agent_step { agent = agent 1; step = index; description = Printf.sprintf "step %d" index }
                  | `Acted action -> Agent_acted { agent = agent 1; action })
                happened
            @ match course with `Working -> [] | `Ended -> [ Agent_finished { agent = agent 1; summary = "" }; Goal_ended { goal = goal 0; ending = Completed { merged = 1 } } ]
          in
          let recorded = List.filter_map (function Protocol.Agent_step { description; _ } -> Some description | _ -> None) body in
          match Chats.shown (Chats.of_events (List.mapi at body) []) (Goal_session { goal = goal 0 }) with
          | None -> Test.fail_reportf "no thread"
          | Some shown ->
              let activities = List.filter_map (function Protocol.Chat_activity { steps } -> Some steps | _ -> None) shown.entries in
              let rec apart = function
                | Protocol.Chat_activity _ :: (Protocol.Chat_activity _ :: _) -> false
                | _ :: rest -> apart rest
                | [] -> true
              in
              let live = match shown.state with Chat_working { step = Some step; _ } -> [ step ] | _ -> [] in
              (match (course, live, List.rev recorded) with
              | `Working, [ step ], newest :: _ -> step = newest
              | `Working, [], [] | `Ended, [], _ -> true
              | _, _, _ -> Test.fail_reportf "the live line is %s" (String.concat "" live))
              && apart shown.entries
              && List.for_all (fun steps -> steps <> []) activities
              && (List.concat activities @ live = recorded || Test.fail_reportf "shown %s" (String.concat ", " (List.concat activities @ live))));
      Test.make ~name:"chats: repeated steps fold into one row each, counted, in the order they first came"
        ~count:(Pbt.count 300)
        Gen.(list_size (int_range 0 20) (oneof_list [ "Drafting the widget"; "Building the widget"; "Checking it"; "Fixing it" ]))
        (fun steps ->
          let folded = Chats.rounds steps in
          let texts = List.map fst folded in
          List.length (List.sort_uniq String.compare texts) = List.length texts
          && List.for_all (fun (text, count) -> count = List.length (List.filter (String.equal text) steps)) folded
          && texts = List.fold_left (fun seen step -> match List.mem step seen with true -> seen | false -> seen @ [ step ]) [] steps);
      Test.make ~name:"chats: a turn's work shows as one activity, under the turn's answer and above the widget it made"
        ~count:(Pbt.count 300) ~print:Print.(pair (list (pair int string)) (list int))
        Gen.(
          pair
            (list_size (int_range 1 12) (pair (int_range 1 9) (oneof_list [ "Drafting the widget"; "Building the widget"; "Checking it" ])))
            (list_size (int_range 0 2) (int_range 1 9)))
        (fun (steps, made) ->
          let author = Chat.Author.person ~key:"checkout:p1" ~name:"Ada" ~colour:"purple" in
          let event ?(author = author) id ms change : Chat.Event.t =
            { id = ulid id; conversation = ulid 0; stamp = Chat.Stamp.next Chat.Stamp.zero ~now:(1_000_000 + ms); author; change }
          in
          let conversation =
            Chat.Conversation.of_events (event 0 0 (Titled "Asked"))
              [
                event 1 0 (Turn { turn = Said { text = "make a dictaphone widget"; context = [] }; quoted = None });
                event ~author:(Chat.Author.assistant ~model:"m") 2 5000 (Turn { turn = Answered { reply_to = ulid 1; text = "Started the widget."; sources = []; tokens = 1 }; quoted = None });
              ]
          in
          let at ts body : Protocol.event = { seq = 0; ts; session = Session_id "s"; body } in
          let timed =
            List.map (fun (second, description) -> (1000. +. float_of_int second, Protocol.Agent_step { agent = agent 1; step = second; description })) steps
            @ List.map (fun second -> (1000.5 +. float_of_int second, Protocol.Widget_made { goal = goal 0; widget = Widget_id "Dictaphone"; path = "Dictaphone.elm"; previous = None; source = None; config = None })) made
          in
          let log =
            List.mapi
              (fun seq (event : Protocol.event) -> { event with seq })
              ([
                 at 1000.2 (Protocol.Goal_created { goal = goal 0; text = "make a dictaphone widget" });
                 at 1000.2 (Goal_contexted { goal = goal 0; items = [ { source = Of_conversation { conversation = thread 0 }; fit = Whole; bytes = 1 } ] });
                 at 1000.3 (Agent_spawned { agent = agent 1; goal = goal 0; parent = None; task = "t"; title = None; role = None });
               ]
              @ List.map (fun (ts, body) -> at ts body) (List.stable_sort (fun (one, _) (other, _) -> Float.compare one other) timed)
              @ [ at 1011. (Agent_finished { agent = agent 1; summary = "" }); at 1011. (Goal_ended { goal = goal 0; ending = Completed { merged = 1 } }) ])
          in
          match Chats.shown (Chats.of_events log [ conversation ]) (Thread_session { conversation = thread 0 }) with
          | None -> Test.fail_reportf "no thread"
          | Some shown ->
              let where found = List.find_index found shown.entries in
              let activities = List.filter_map (function Protocol.Chat_activity { steps } -> Some steps | _ -> None) shown.entries in
              let cards = List.filter (function Protocol.Chat_made _ -> true | _ -> false) shown.entries in
              let activity = where (function Protocol.Chat_activity _ -> true | _ -> false) and answer = where (function Protocol.Chat_answered _ -> true | _ -> false) in
              (match activities with [ rows ] -> List.length rows = List.length (Chats.rounds (List.map snd steps)) | _ -> Test.fail_reportf "%d activities" (List.length activities))
              && Option.compare Int.compare answer activity < 0
              && List.length cards = Int.min 1 (List.length made)
              && Option.fold ~none:true ~some:(fun card -> Option.compare Int.compare activity (Some card) < 0) (where (function Protocol.Chat_made _ -> true | _ -> false)));
      Test.make ~name:"chats: a step the agent has spoken after leaves the work activity; the steps it has not spoken after stay"
        ~count:(Pbt.count 300)
        Gen.(list_size (int_range 0 10) (oneof_list [ `Step; `Spoken ]))
        (fun happened ->
          let at seq body : Protocol.event = { seq; ts = 8000. +. float_of_int seq; session = Session_id "s"; body } in
          let body =
            [ Protocol.Goal_created { goal = goal 0; text = "a dictaphone widget" }; Agent_spawned { agent = agent 1; goal = goal 0; parent = None; task = "t"; title = None; role = None } ]
            @ List.mapi
                (fun index -> function
                  | `Step -> Protocol.Agent_step { agent = agent 1; step = index; description = Printf.sprintf "step %d" index }
                  | `Spoken -> Agent_message { agent = agent 1; turn = index; text = Printf.sprintf "said %d" index })
                happened
            @ [ Agent_finished { agent = agent 1; summary = "" }; Goal_ended { goal = goal 0; ending = Completed { merged = 1 } } ]
          in
          let unspoken =
            List.filter_map Fun.id
              (List.mapi
                 (fun index -> function
                   | `Step when not (List.mem `Spoken (List.drop (index + 1) happened)) -> Some (Printf.sprintf "step %d" index)
                   | `Step | `Spoken -> None)
                 happened)
          in
          Option.fold ~none:false
            ~some:(fun (shown : Protocol.chat_thread) ->
              List.concat (List.filter_map (function Protocol.Chat_activity { steps } -> Some steps | _ -> None) shown.entries) = unspoken)
            (Chats.shown (Chats.of_events (List.mapi at body) []) (Goal_session { goal = goal 0 })));
      Test.make ~name:"chats: the live line never repeats the model's words, nor a step the model has spoken after"
        ~count:(Pbt.count 200)
        Gen.(
          triple (int_range 0 3)
            (string_size ~gen:(oneof_list [ 'f'; 'o'; 'u'; 'n'; 'd'; ' ' ]) (int_range 1 20))
            (oneof_list [ `Said_then_step; `Step_then_spoken; `Step_alone ]))
        (fun (g, words, order) ->
          let at seq body : Protocol.event = { seq; ts = 6000. +. float_of_int seq; session = Session_id "s"; body } in
          let said turn text = Protocol.Agent_message { agent = agent 1; turn; text } and stepped = Protocol.Agent_step { agent = agent 1; step = 1; description = words } in
          let body =
            [ Protocol.Goal_created { goal = goal g; text = "open sqlgg project" }; Agent_spawned { agent = agent 1; goal = goal g; parent = None; task = "t"; title = None; role = None } ]
            @ (match order with `Said_then_step -> [ said 1 words; stepped ] | `Step_then_spoken -> [ stepped; said 2 "Opening" ] | `Step_alone -> [ stepped ])
          in
          match (order, Option.map (fun (shown : Protocol.chat_thread) -> shown.state) (Chats.shown (Chats.of_events (List.mapi at body) []) (Goal_session { goal = goal g }))) with
          | (`Said_then_step | `Step_then_spoken), Some (Chat_working { step = Some step; _ }) -> step <> words
          | `Step_alone, Some (Chat_working { step = Some step; _ }) -> step = words
          | _, _ -> false);
      Test.make ~name:"chats: a reply shows once: no two replies in a row carry the same words unless the log has two replies with them"
        ~count:(Pbt.count 400)
        ~print:
          Print.(
            list (function
              | `Create g -> Printf.sprintf "Create %d" g
              | `Spawn (a, g) -> Printf.sprintf "Spawn %d in %d" a g
              | `Step a -> Printf.sprintf "Step %d" a
              | `Speak (a, turn, text) -> Printf.sprintf "Speak %d in turn %d: %S" a turn text
              | `Finish (a, text) -> Printf.sprintf "Finish %d: %S" a text
              | `Follow g -> Printf.sprintf "Follow %d" g))
        Gen.(
          let replies = oneof_list [ "Done."; "beta_marker is 42 now."; "Added two lines:\n- lib/a.ml, above `let add`:\n```ocaml\n(* note *)\n```" ] in
          list_size (int_range 0 30)
            (oneof_weighted
               [
                 (1, map (fun g -> `Create g) (int_range 0 1));
                 (2, map2 (fun a g -> `Spawn (a, g)) (int_range 0 2) (int_range 0 1));
                 (2, map (fun a -> `Step a) (int_range 0 2));
                 (4, map3 (fun a turn text -> `Speak (a, turn, text)) (int_range 0 2) (int_range 0 2) replies);
                 (3, map2 (fun a text -> `Finish (a, text)) (int_range 0 2) replies);
                 (1, map (fun g -> `Follow g) (int_range 0 1));
               ]))
        (fun ops ->
          let ops =
            List.rev
              (List.fold_left
                 (fun past op ->
                   let known =
                     match op with
                     | `Step a | `Speak (a, _, _) | `Finish (a, _) ->
                         List.exists (function `Spawn (b, _) -> b = a | _ -> false) past
                         && not (List.exists (function `Finish (b, _) -> b = a | _ -> false) past)
                     | `Spawn (_, g) | `Follow g -> List.exists (function `Create made -> made = g | _ -> false) past
                     | `Create _ -> true
                   in
                   if known then op :: past else past)
                 [] ops)
          in
          let body = function
            | `Create g -> Protocol.Goal_created { goal = goal g; text = "change something" }
            | `Spawn (a, g) -> Agent_spawned { agent = agent a; goal = goal g; parent = None; task = "t"; title = None; role = None }
            | `Step a -> Agent_step { agent = agent a; step = 1; description = "writing" }
            | `Speak (a, turn, text) -> Agent_message { agent = agent a; turn; text = Option.value ~default:"" (Plan.public_message text) }
            | `Finish (a, summary) -> Agent_finished { agent = agent a; summary }
            | `Follow g -> Goal_followed { goal = goal g; turn = 1; text = "again"; target = To_goal; by = None; comment = None }
          in
          let log = List.mapi (fun seq op : Protocol.event -> { seq; ts = 7000. +. float_of_int seq; session = Session_id "s"; body = body op }) ops in
          let replies text =
            let spoken =
              List.sort_uniq compare
                (List.filter_map (function `Speak (a, turn, said) when Plan.public_message said = Plan.public_message text -> Some (a, turn) | _ -> None) ops)
            in
            let finished =
              List.filter_map
                (fun (at, op) ->
                  match op with
                  | `Finish (a, summary) when summary = text ->
                      let before = List.rev (List.filteri (fun earlier _ -> earlier < at) ops) in
                      let last = List.find_map (function `Speak (b, _, said) when b = a -> Some said | _ -> None) before in
                      let earlier = List.find_opt (function `Finish (b, _) -> b = a | _ -> false) before in
                      (match (earlier, last) with None, Some said when Plan.public_message said = Plan.public_message text -> None | _ -> Some at)
                  | _ -> None)
                (List.mapi (fun at op -> (at, op)) ops)
            in
            List.length spoken + List.length finished
          in
          let rec once = function
            | Protocol.Chat_answered { text; _ } :: (Chat_answered { text = next; _ } :: _ as rest) -> (text <> next || replies text >= 2) && once rest
            | _ :: rest -> once rest
            | [] -> true
          in
          let t = Chats.of_events log [] in
          List.for_all
            (fun g -> Option.fold ~none:true ~some:(fun (shown : Protocol.chat_thread) -> once shown.entries) (Chats.shown t (Goal_session { goal = goal g })))
            [ 0; 1 ]);
      Test.make ~name:"chats: an agent that speaks its last words and finishes with them shows them once, whole" ~count:(Pbt.count 100)
        Gen.(pair (int_range 0 30) (oneof_list [ "beta_marker is 42 now."; "Added two lines:\n- lib/a.ml, above `let add`:\n```ocaml\n(* note *)\n```" ]))
        (fun (g, reply) ->
          let at seq body : Protocol.event = { seq; ts = 8000. +. float_of_int seq; session = Session_id "s"; body } in
          let log =
            List.mapi at
              [ Protocol.Goal_created { goal = goal g; text = "change something" }; Agent_spawned { agent = agent g; goal = goal g; parent = None; task = "t"; title = None; role = None };
                Agent_message { agent = agent g; turn = 1; text = "Writing the marker." };
                Agent_message { agent = agent g; turn = 2; text = Option.value ~default:"" (Plan.public_message reply) };
                Agent_finished { agent = agent g; summary = reply } ]
          in
          match Chats.shown (Chats.of_events log []) (Goal_session { goal = goal g }) with
          | Some { entries; _ } -> List.filter_map (function Protocol.Chat_answered { text; _ } -> Some text | _ -> None) entries = [ "Writing the marker."; reply ]
          | None -> false);
      Test.make ~name:"chats: a failed agent's reason survives goal completion without changes" ~count Gen.(pair (int_range 0 30) (int_range 0 30))
        (fun (g, a) ->
          let reason = Printf.sprintf "Agent %d could not make the widget." a in
          let log = events [ Create g; Spawn (a, g); Step a; Fail (a, reason); End (g, Completed { merged = 0 }) ] in
          let chats = Chats.of_events log [] in
          match Chats.shown chats (Goal_session { goal = goal g }) with
          | Some { state = Chat_failed; entries; _ } -> List.mem (Protocol.Chat_failed_reply { reason; report = None }) entries
          | Some _ | None -> false);
    ]
