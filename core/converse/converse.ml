open Lwt.Syntax

type listing = Current | Pinned | Archived | Shared | All
type selection = { query : string option; listing : listing; worktree : string option; branch : string option; limit : int }

type posted = {
  conversation : Protocol.conversation_id;
  turn : string;
  answer : (Agents.answered, Protocol.question_fault) result Lwt.t;
}

type t = {
  log : Log.t;
  project : string;
  home : string;
  here : string;  (** The worktree the core runs in, relative to the main checkout. *)
  identity : Chat.Home.identity;
  store : Chat.Store.t;
  agents : Agents.t;
  hub : Integration.Hub.t;
  mutable secrets : float * Chat.Redaction.secret list;
  mutable index : (int * Chat.Index.t) option;  (** The search index and the store version it was built at. *)
}

(** Where a posted turn goes: the first turn of a new conversation, or a follow-up in one with its earlier turns. *)
type destination = Opening of Chat.Ulid.t | Following of Chat.Conversation.t

let now () = int_of_float (Unix.gettimeofday () *. 1000.)

let create log ~project ~agents ~hub =
  let home = Chat.Home.resolve project in
  let here = Result.fold ~ok:(fun (place : Chat.Event.place) -> place.worktree) ~error:(fun (`Event _) -> ".") (Chat.Home.place ~home project) in
  Result.bind (Chat.Home.identity ~home) (fun identity ->
      Result.map
        (fun store -> { log; project; home; here; identity; store; agents; hub; secrets = (0., []); index = None })
        (Chat.Store.open_ ~home))

let person t (Protocol.Person_id id) ~name ~colour = Chat.Author.person ~key:(Chat.Ulid.to_string t.identity.checkout ^ ":" ^ id) ~name ~colour

let unwritable = function
  | `Store (Chat.Store.Unwritable { path; report } | Unreadable { path; report }) -> Protocol.Threads_unwritable { path; report }

let migrate t ~asker =
  let fresh = Chat.Ledger.unknown (Chat.Store.ledger t.store) (Chat.Migration.events ~identity:t.identity ~asker (Log.since t.log 0)) in
  Result.map_error unwritable (Result.map (fun () -> List.length fresh) (Chat.Store.record t.store fresh))

let event t ~author conversation change : Chat.Event.t =
  { id = Chat.Ulid.fresh ~time:(now ()); conversation; stamp = Chat.Store.stamp t.store; author; change }

let placed t ~author conversation =
  Result.to_list
    (Result.map (fun place -> event t ~author conversation (Placed { project = t.identity.project; place })) (Chat.Home.place ~home:t.home t.project))

let found t (Protocol.Conversation_id key as id) =
  match Result.map (Chat.Ledger.conversation (Chat.Store.ledger t.store)) (Chat.Ulid.of_string key) with
  | Ok (Some ({ fate = Live; _ } as conversation)) -> Ok conversation
  | Ok (Some { fate = Deleted | Hidden; _ }) -> Error (Protocol.Conversation_gone { conversation = id })
  | Ok None | Error (`Ulid _) -> Error (Protocol.Conversation_not_found { conversation = id })

let secrets t =
  let stamp, known = t.secrets in
  if Unix.gettimeofday () -. stamp < 60. then Lwt.return known
  else
    let+ given = Integration.Hub.secrets t.hub in
    let known = List.filter_map Chat.Redaction.secret given in
    t.secrets <- (Unix.gettimeofday (), known);
    known

let kept t id events =
  match Chat.Store.record t.store events with
  | Error error -> Lwt.return_error (unwritable error)
  | Ok () -> (
      match Chat.Ledger.conversation (Chat.Store.ledger t.store) id with
      | Some { visibility = Shared; _ } ->
          let* secrets = secrets t in
          Lwt.return (Result.map_error unwritable (Result.map ignore (Chat.Store.publish t.store ~secrets id)))
      | Some { visibility = Private; _ } | None -> Lwt.return_ok ())

let recall t conversation = Result.to_option (Result.map Chat.Recall.prompt (found t conversation))

let resolved t context =
  match Assist.Context.parse context with
  | Error (`Context error) -> Lwt.return_error (Protocol.Context_refused { error = Assist.Context.json_of_error error })
  | Ok items ->
      Lwt.map
        (Result.map_error (fun (`Context error) -> Protocol.Context_refused { error = Assist.Context.json_of_error error }))
        (Assist.Context.resolve ~project:t.project ~hub:t.hub ~recall:(recall t) t.log items)

let posted t ~author ~context ?action destination text =
  let id, recalled = match destination with Opening id -> (id, "") | Following conversation -> (conversation.id, Chat.Recall.prompt conversation) in
  match String.trim text with
  | "" -> Lwt.return_error Protocol.Turn_empty
  | text when String.length text > 16_384 -> Lwt.return_error (Protocol.Turn_too_long { length = String.length text })
  | text -> (
      let* context = resolved t context in
      match context with
      | Error problem -> Lwt.return_error problem
      | Ok context -> (
          let conversation = Protocol.Conversation_id (Chat.Ulid.to_string id) in
          let said = event t ~author id (Turn { turn = Said { text; context = List.map Assist.Context.to_protocol context }; quoted = None }) in
          match Agents.ask t.agents ~thread:(Some { conversation; turn = Chat.Ulid.to_string said.id }) ~recalled ~context ?action text with
          | Error problem -> Lwt.return_error problem
          | Ok (_, outcome) -> (
              let* kept_said = kept t id ((match destination with Opening _ -> placed t ~author id | Following _ -> []) @ [ said ]) in
              match kept_said with
              | Error problem -> Lwt.return_error problem
              | Ok () ->
                  let answer =
                    let* outcome = outcome in
                    let turn : Chat.Event.turn =
                      match outcome with
                      | Ok (answered : Agents.answered) -> Answered { reply_to = said.id; text = answered.answer; sources = answered.sources; tokens = answered.tokens }
                      | Error fault -> Unanswered { reply_to = said.id; fault }
                    in
                    let model = match outcome with Ok answered -> answered.model | Error _ -> "Ask" in
                    let+ _ = kept t id [ event t ~author:(Chat.Author.assistant ~model) id (Turn { turn; quoted = None }) ] in
                    outcome
                  in
                  Lwt.return_ok { conversation; turn = Chat.Ulid.to_string said.id; answer })))

let ask t ~author ~context text = posted t ~author ~context (Opening (Chat.Ulid.fresh ~time:(now ()))) text

let action t ~author (action : Protocol.provider_action) =
  let title = match action with Review_working_tree -> "Review uncommitted changes" in
  posted t ~author ~context:(`List []) ~action (Opening (Chat.Ulid.fresh ~time:(now ()))) title

let reply t ~author ~context conversation text =
  match found t conversation with
  | Error problem -> Lwt.return_error problem
  | Ok found -> posted t ~author ~context (Following found) text

let steer t ~author conversation text =
  Option.map
    (fun deliver ->
      match (found t conversation, String.trim text) with
      | Error problem, _ -> Lwt.return_error problem
      | Ok _, "" -> Lwt.return_error Protocol.Turn_empty
      | Ok _, text when String.length text > 16_384 -> Lwt.return_error (Protocol.Turn_too_long { length = String.length text })
      | Ok found, text ->
          let said = event t ~author found.id (Turn { turn = Said { text; context = [] }; quoted = None }) in
          let* result = deliver text in
          match result with
          | Error report -> Lwt.return_error (Protocol.Correction_refused { report })
          | Ok () -> kept t found.id [ said ])
    (Agents.steer_question t.agents conversation)

let fork t ~author conversation ~turn =
  Result.bind (found t conversation) (fun source ->
      match Chat.Ulid.of_string turn with
      | Error (`Ulid _) -> Error (Protocol.Turn_not_found { conversation; turn })
      | Ok through -> (
          match
            Chat.Fork.events ~source ~through ~author (fun () -> (Chat.Ulid.fresh ~time:(now ()), Chat.Store.stamp t.store))
          with
          | Error (`Fork (Chat.Fork.No_such_turn _)) -> Error (Protocol.Turn_not_found { conversation; turn })
          | Ok (id, events) ->
              Result.map
                (fun () -> Protocol.Conversation_id (Chat.Ulid.to_string id))
                (Result.map_error unwritable (Chat.Store.record t.store (placed t ~author id @ events)))))

let set t ~author conversation setting =
  match found t conversation with
  | Error problem -> Lwt.return_error problem
  | Ok found -> (
      let changed change = kept t found.id [ event t ~author found.id change ] in
      match (setting : Protocol.conversation_setting) with
      | Set_title { title } -> (
          match String.trim title with
          | "" -> Lwt.return_error Protocol.Title_empty
          | title when String.length title > 200 -> Lwt.return_error (Protocol.Title_too_long { length = String.length title })
          | title -> changed (Titled title))
      | Set_pinned -> changed (Pin Pinned)
      | Set_unpinned -> changed (Pin Unpinned)
      | Set_archived -> changed (Shelf Archived)
      | Set_restored -> changed (Shelf Active)
      | Set_shared -> (
          let shared = event t ~author found.id (Visibility Shared) in
          let* secrets = secrets t in
          let refused =
            List.find_map
              (fun event ->
                match Chat.Redaction.published secrets event with
                | Ok _ -> None
                | Error (`Redaction (Chat.Redaction.Token_shaped shape)) -> Some shape
                | Error (`Redaction Chat.Redaction.Secret_remains) -> Some "known_secret")
              (List.filter (fun event -> Chat.Event.reach event = Published) (Chat.Ledger.of_conversation (Chat.Store.ledger t.store) found.id))
          in
          match refused with
          | Some shape -> Lwt.return_error (Protocol.Secret_left { conversation; shape })
          | None ->
              let* () = Worktree.excluded ~project:t.home in
              kept t found.id [ shared ])
      | Set_private ->
          Lwt.return
            (Result.bind
               (Result.map_error unwritable (Chat.Store.record t.store [ event t ~author found.id (Visibility Private) ]))
               (fun () -> Result.map_error unwritable (Chat.Store.withdraw t.store found.id)))
      | Set_deleted -> changed (if Chat.Author.key author = Chat.Author.key found.starter then Deleted else Hidden))

let command t ~author (command : Protocol.command) =
  match command with
  | Conversation_ask { question; context } ->
      Lwt.map
        (Result.map (fun (posted : posted) ->
             Lwt.async (fun () -> Lwt.map ignore posted.answer);
             Some (Protocol.Conversation_started { conversation = posted.conversation; turn = posted.turn })))
        (ask t ~author ~context question)
  | Conversation_reply { conversation; text; context } ->
      Lwt.map
        (Result.map (fun (posted : posted) ->
             Lwt.async (fun () -> Lwt.map ignore posted.answer);
             None))
        (reply t ~author ~context conversation text)
  | Conversation_fork { conversation; turn } ->
      Lwt.return (Result.map (fun conversation -> Some (Protocol.Conversation_started { conversation; turn })) (fork t ~author conversation ~turn))
  | Conversation_set { conversation; setting } -> Lwt.map (Result.map (fun () -> None)) (set t ~author conversation setting)
  | other ->
      Lwt.return_error
        (Protocol.Wrong_channel { kind = (match Protocol.command_to_json other with `Assoc (("kind", `String kind) :: _) -> kind | _ -> "") })

let time millis =
  let t = Unix.gmtime (float_of_int millis /. 1000.) in
  Printf.sprintf "%04d-%02d-%02dT%02d:%02d:%02dZ" (t.tm_year + 1900) (t.tm_mon + 1) t.tm_mday t.tm_hour t.tm_min t.tm_sec

let described (conversation : Chat.Conversation.t) =
  let place (place : Chat.Event.place) =
    [ ("worktree", `String place.worktree); ("branch", Option.fold ~none:`Null ~some:(fun name -> `String name) place.branch) ]
  in
  [
    ("starter", Chat.Author.to_json conversation.starter);
    ( "origin",
      Option.fold ~none:`Null
        ~some:(fun (origin : Chat.Conversation.origin) -> `Assoc (("project", `String (Chat.Ulid.to_string origin.project)) :: place origin.place))
        conversation.origin );
    ("linked", `List (List.map (fun linked -> `Assoc (place linked)) conversation.linked));
    ("pin", `String (match conversation.pin with Pinned -> "pinned" | Unpinned -> "unpinned"));
    ("shelf", `String (match conversation.shelf with Active -> "active" | Archived -> "archived"));
    ("visibility", `String (match conversation.visibility with Shared -> "shared" | Private -> "private"));
  ]

let listed t { query; listing; worktree; branch; limit } =
  let ledger = Chat.Store.ledger t.store in
  let all = List.filter (fun (c : Chat.Conversation.t) -> c.fate = Live) (Chat.Ledger.conversations ledger) in
  let index =
    match t.index with
    | Some (version, index) when version = Chat.Store.version t.store -> index
    | Some _ | None ->
        let index = Chat.Index.build all in
        t.index <- Some (Chat.Store.version t.store, index);
        index
  in
  let matching =
    Option.fold ~none:all
      ~some:(fun query ->
        match String.trim query with
        | "" -> all
        | query -> List.filter_map (fun id -> List.find_opt (fun (c : Chat.Conversation.t) -> Chat.Ulid.compare c.id id = 0) all) (Chat.Index.search index query))
      query
  in
  let shown =
    match listing with
    | Current ->
        let current = List.filter (fun (c : Chat.Conversation.t) -> c.shelf = Active) matching in
        List.filter (fun (c : Chat.Conversation.t) -> c.pin = Pinned) current @ List.filter (fun (c : Chat.Conversation.t) -> c.pin = Unpinned) current
    | Pinned -> List.filter (fun (c : Chat.Conversation.t) -> c.pin = Pinned) matching
    | Archived -> List.filter (fun (c : Chat.Conversation.t) -> c.shelf = Archived) matching
    | Shared -> List.filter (fun (c : Chat.Conversation.t) -> c.visibility = Shared) matching
    | All -> matching
  in
  let places (c : Chat.Conversation.t) =
    Option.fold ~none:[] ~some:(fun (origin : Chat.Conversation.origin) -> [ origin.place ]) c.origin @ c.linked
  in
  let shown =
    List.filter
      (fun c ->
        List.exists
          (fun (place : Chat.Event.place) ->
            Option.fold ~none:true ~some:(fun wanted -> wanted = place.worktree) worktree
            && Option.fold ~none:true ~some:(fun wanted -> Some wanted = place.branch) branch)
          (places c)
        || (worktree, branch) = (None, None))
      shown
  in
  let row (c : Chat.Conversation.t) =
    let text (turn : Chat.Conversation.turn) = match turn.turn with Said { text; _ } | Answered { text; _ } -> text | Unanswered _ -> "" in
    `Assoc
      ([
         ("id", `String (Chat.Ulid.to_string c.id));
         ("title", `String c.title);
         ("started", `String (time c.started.time));
         ("updated", `String (time c.updated.time));
         ("authors", `List (List.map Chat.Author.to_json c.authors));
         ("turns", `Int (List.length c.turns));
         ( "preview",
           `String (Option.fold ~none:"" ~some:(fun turn -> fst (Assist.Clip.cut ~room:140 (String.trim (text turn)))) (List.nth_opt (List.rev c.turns) 0)) );
         ("forked", `Bool (Option.is_some c.fork));
       ]
      @ described c)
  in
  `Assoc
    [
      ("threads", `List (List.map row (List.filteri (fun at _ -> at < max 1 limit) shown)));
      ("total", `Int (List.length shown));
      ( "places",
        `List
          (List.map
             (fun ((place : Chat.Event.place), count) ->
               `Assoc
                 [
                   ("worktree", `String place.worktree);
                   ("branch", Option.fold ~none:`Null ~some:(fun name -> `String name) place.branch);
                   ("threads", `Int count);
                 ])
             (List.fold_left
                (fun counted place ->
                  match List.assoc_opt place counted with
                  | Some count -> (place, count + 1) :: List.remove_assoc place counted
                  | None -> counted @ [ (place, 1) ])
                [] (List.concat_map places all))) );
      ("query", Option.fold ~none:`Null ~some:(fun query -> `String query) query);
    ]

let shown t conversation =
  Result.map
    (fun (c : Chat.Conversation.t) ->
      let events = Log.since t.log 0 in
      let pending =
        List.find_map
          (fun (asked : Protocol.event) ->
            match asked.body with
            | Question_asked { question = Question_id key as question; conversation = Some within; _ } when within = conversation ->
                let later = List.filter (fun (event : Protocol.event) -> event.seq > asked.seq) events in
                let settled =
                  List.exists
                    (fun (event : Protocol.event) ->
                      match event.body with
                      | Question_answered { question = settled; _ } | Question_failed { question = settled; _ } -> settled = question
                      | _ -> false)
                    later
                in
                if settled then None
                else
                  Some
                    (`Assoc
                      [
                        ("question", `String key);
                        ( "steps",
                          `List
                            (List.filter_map
                               (fun (event : Protocol.event) ->
                                 match event.body with Question_step { question = stepped; description; _ } when stepped = question -> Some (`String description) | _ -> None)
                               later) );
                      ])
            | _ -> None)
          (List.rev events)
      in
      let steps (turn : Chat.Conversation.turn) =
        List.find_map
          (fun (asked : Protocol.event) ->
            match asked.body with
            | Question_asked { question; turn = Some key; _ } when key = Chat.Ulid.to_string turn.id ->
                Some
                  (List.filter_map
                     (fun (event : Protocol.event) ->
                       match event.body with Question_step { question = stepped; description; _ } when stepped = question -> Some (`String description) | _ -> None)
                     events)
            | _ -> None)
          events
      in
      let turn (turn : Chat.Conversation.turn) =
        let ulid id = `String (Chat.Ulid.to_string id) in
        `Assoc
          ([
             ("id", ulid turn.id);
             ("author", Chat.Author.to_json turn.author);
             ("time", `String (time turn.stamp.time));
             ("quoted", Option.fold ~none:`Null ~some:ulid turn.quoted);
           ]
          @
          match turn.turn with
          | Said { text; context } ->
              [
                ("kind", `String "said");
                ("text", `String text);
                ("context", `List (List.map Protocol.context_item_to_json context));
                ("steps", `List (Option.value ~default:[] (steps turn)));
              ]
          | Answered { reply_to; text; sources; tokens } ->
              [
                ("kind", `String "answered");
                ("text", `String text);
                ("reply_to", ulid reply_to);
                ("sources", `List (List.map Protocol.citation_to_json sources));
                ("tokens", `Int tokens);
              ]
          | Unanswered { reply_to; fault } -> [ ("kind", `String "unanswered"); ("reply_to", ulid reply_to); ("fault", Protocol.question_fault_to_json fault) ])
      in
      `Assoc
        ([
           ("id", `String (Chat.Ulid.to_string c.id));
           ("title", `String c.title);
           ("started", `String (time c.started.time));
           ("updated", `String (time c.updated.time));
           ("authors", `List (List.map Chat.Author.to_json c.authors));
           ("turns", `List (List.map turn c.turns));
           ("pending", Option.value ~default:`Null pending);
           ( "fork",
             Option.fold ~none:`Null
               ~some:(fun (fork : Chat.Conversation.fork) ->
                 `Assoc
                   [
                     ("source", `String (Chat.Ulid.to_string fork.source));
                     ("through", `String (Chat.Ulid.to_string fork.through));
                     ( "title",
                       Option.fold ~none:`Null
                         ~some:(fun (source : Chat.Conversation.t) -> `String source.title)
                         (Chat.Ledger.conversation (Chat.Store.ledger t.store) fork.source) );
                   ])
               c.fork );
           ( "file",
             match c.visibility with
             | Shared -> `String (Filename.concat (Filename.concat ".teaide" "threads") (Chat.Ulid.to_string c.id ^ ".jsonl"))
             | Private -> `Null );
         ]
        @ described c))
    (found t conversation)

let cited t ~commit =
  let wanted = String.trim commit in
  let safe = wanted <> "" && String.for_all (fun c -> (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || String.contains "~^._/-" c) wanted && wanted.[0] <> '-' in
  let+ message =
    if safe then
      Lwt.catch
        (fun () -> Lwt_process.pread ~stderr:`Dev_null ("git", [| "git"; "-C"; t.home; "log"; "-1"; "--format=%B"; wanted; "--" |]))
        (fun _ -> Lwt.return "")
    else Lwt.return ""
  in
  let prefix = "TeaIDE-Thread:" in
  let named =
    List.filter_map
      (fun line ->
        let line = String.trim line in
        if String.starts_with ~prefix line then Some (String.trim (String.sub line (String.length prefix) (String.length line - String.length prefix))) else None)
      (String.split_on_char '\n' message)
  in
  `Assoc
    [
      ("commit", `String wanted);
      ( "threads",
        `List
          (List.map
             (fun key ->
               Result.fold
                 ~ok:(fun (c : Chat.Conversation.t) -> `Assoc [ ("id", `String key); ("title", `String c.title); ("found", `Bool true) ])
                 ~error:(fun _ -> `Assoc [ ("id", `String key); ("title", `Null); ("found", `Bool false) ])
                 (found t (Protocol.Conversation_id key)))
             named) );
    ]

let exported t conversation =
  Result.map
    (fun (c : Chat.Conversation.t) -> `Assoc [ ("id", `String (Chat.Ulid.to_string c.id)); ("title", `String c.title); ("markdown", `String (Chat.Transcript.markdown c)) ])
    (found t conversation)

let recorded t seen =
  let+ () = Chat.Store.grown t.store seen in
  let fresh = Chat.Store.since t.store seen in
  ( seen + List.length fresh,
    List.map
      (fun (event : Chat.Event.t) ->
        Protocol.Conversation_recorded { conversation = Conversation_id (Chat.Ulid.to_string event.conversation); event = Chat.Event.to_json event })
      (List.filter (fun event -> Chat.Event.reach event = Published) fresh) )

let grown t = Chat.Store.grown t.store (Chat.Store.version t.store)

let watch t ~owner =
  let rec imported () =
    let* () = Lwt_unix.sleep 2. in
    ignore (Chat.Store.import t.store);
    imported ()
  in
  let goals = Hashtbl.create 8 in
  let link goal worktree branch =
    List.iter
      (fun id ->
        match (Chat.Event.place ~worktree:(if t.here = "." then worktree else t.here ^ "/" ^ worktree) ~branch:(Some branch), Chat.Ledger.conversation (Chat.Store.ledger t.store) id) with
        | Ok place, Some conversation when not (List.mem place conversation.linked) -> ignore (kept t id [ event t ~author:owner id (Linked place) ])
        | Ok _, (Some _ | None) | Error (`Event _), _ -> ())
      (Option.value ~default:[] (Hashtbl.find_opt goals goal))
  in
  let rec followed seen =
    let* events = Log.after t.log seen in
    List.iter
      (fun (event : Protocol.event) ->
        match event.body with
        | Goal_contexted { goal = Goal_id goal; items } ->
            Hashtbl.replace goals goal
              (List.filter_map
                 (fun (item : Protocol.context_item) ->
                   match item.source with Of_conversation { conversation = Conversation_id key } -> Result.to_option (Chat.Ulid.of_string key) | _ -> None)
                 items)
        | Goal_launched { goal = Goal_id goal; branch; _ } -> link goal (".teaide/worktrees/" ^ goal) branch
        | Agent_spawned { agent = Agent_id agent; goal = Goal_id goal; parent = Some _; _ } ->
            link goal (".teaide/worktrees/" ^ goal ^ "-" ^ agent) ("teaide/" ^ goal ^ "-" ^ agent)
        | _ -> ())
      events;
    followed (seen + List.length events)
  in
  Lwt.join [ imported (); followed 0 ]

let chats t =
  Chats.of_events (Log.since t.log 0)
    (List.filter (fun (c : Chat.Conversation.t) -> c.fate = Live && c.shelf = Active) (Chat.Ledger.conversations (Chat.Store.ledger t.store)))

let chat_rows t = `Assoc [ ("chats", `List (List.map Protocol.chat_row_to_json (Chats.rows (chats t)))) ]

let chat_state t session = Option.map (fun (thread : Protocol.chat_thread) -> thread.state) (Chats.shown (chats t) session)

let chat t (session : Protocol.session_ref) =
  Option.to_result
    ~none:
      (match session with
      | Goal_session { goal } -> Protocol.Goal_not_found { goal }
      | Thread_session { conversation } -> Protocol.Conversation_not_found { conversation })
    (Option.map Protocol.chat_thread_to_json (Chats.shown (chats t) session))

let started t ~by ~context (Protocol.Conversation_id key as conversation) text =
  match found t conversation with
  | Error problem -> Lwt.return_error problem
  | Ok _ ->
      Lwt.map
        (fun context -> Result.bind context (fun context -> Agents.start t.agents ~context ~by:(Some by) text))
        (resolved t (`List (`Assoc [ ("kind", `String "conversation"); ("conversation", `String key) ] :: context)))
