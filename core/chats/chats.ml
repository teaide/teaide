(** What a goal's thread holds, in the order it happened. *)
type said =
  | Words of string  (** The person's words: the goal, a follow-up, an answer to a decision. *)
  | Step of { agent : Protocol.agent_id; text : string }
  | Summary of string  (** What an agent said when it finished. *)
  | Made of Protocol.widget_id

(** One thing of a goal's thread, when it happened and the turn of the session it came in. *)
type item = { at : float; turn : int; said : said }

(** How far an agent got. *)
type phase = Spawned | Working of { step : string; at : float } | Settled

type agent = { id : Protocol.agent_id; goal : Protocol.goal_id; turn : int; phase : phase }

(** A decision an agent waits on. *)
type waiting = { decision : Protocol.decision_id; asker : Protocol.agent_id; question : string; options : string list; asked : float }

(** Whether a goal is still going on. *)
type course = Going | Ended of { ending : Protocol.goal_ending; at : float }

type goal = {
  id : Protocol.goal_id;
  text : string;
  owner : Protocol.conversation_id option;  (** The Ask thread it was started from. *)
  course : course;
  turn : int;
  items : item list;  (** Newest first. *)
  touched : float;
}

(** Whether a read-only question is still being answered. *)
type answering = Pending | Answered

(** A read-only question of an Ask thread, as the log tells it. *)
type question = {
  asked : Protocol.question_id;
  conversation : Protocol.conversation_id option;
  turn : string option;  (** The turn of the thread that asks it. *)
  since : float;
  steps : (float * string) list;  (** Newest first. *)
  answering : answering;
}

type t = { goals : goal list; agents : agent list; waiting : waiting list; questions : question list; threads : Chat.Conversation.t list }

(** A part of a chat's standing: the state, and when it came to be. *)
type part = { state : Protocol.chat_state; at : float }

let of_events events threads =
  let settle t (event : Protocol.event) =
    let goal id change t = { t with goals = List.map (fun (g : goal) -> if g.id = id then change { g with touched = event.ts } else g) t.goals } in
    let agent id change t = { t with agents = List.map (fun (a : agent) -> if a.id = id then change a else a) t.agents } in
    let said id said = goal id (fun g -> { g with items = { at = event.ts; turn = g.turn; said } :: g.items }) in
    let goal_of id = Option.map (fun (a : agent) -> a.goal) (List.find_opt (fun (a : agent) -> a.id = id) t.agents) in
    let question id change = { t with questions = List.map (fun (q : question) -> if q.asked = id then change q else q) t.questions } in
    let unwaited keep t = { t with waiting = List.filter keep t.waiting } in
    match event.body with
    | Goal_created { goal = id; _ } when List.exists (fun (g : goal) -> g.id = id) t.goals -> t
    | Goal_created { goal = id; text } ->
        { t with goals = t.goals @ [ { id; text; owner = None; course = Going; turn = 0; items = [ { at = event.ts; turn = 0; said = Words text } ]; touched = event.ts } ] }
    | Goal_contexted { goal = id; items } ->
        let started_from =
          List.find_map (fun (item : Protocol.context_item) -> match item.source with Of_conversation { conversation } -> Some conversation | _ -> None) items
        in
        goal id (fun g -> { g with owner = Option.fold ~none:started_from ~some:Option.some g.owner }) t
    | Goal_followed { goal = id; turn; text; _ } -> said id (Words text) (goal id (fun g -> { g with course = Going; turn }) t)
    | Goal_rewound { goal = id; turn } ->
        let dropped (a : agent) = a.goal = id && a.turn = turn in
        let rewound = goal id (fun g -> { g with items = List.filter (fun (item : item) -> item.turn <> turn) g.items }) t in
        unwaited
          (fun (w : waiting) -> not (List.exists (fun (a : agent) -> a.id = w.asker && dropped a) t.agents))
          { rewound with agents = List.filter (fun (a : agent) -> not (dropped a)) rewound.agents }
    | Goal_budget_raised { goal = id; _ } -> goal id (fun g -> { g with course = Going }) t
    | Goal_ended { goal = id; ending } ->
        unwaited (fun (w : waiting) -> goal_of w.asker <> Some id) (goal id (fun g -> { g with course = Ended { ending; at = event.ts } }) t)
    | Agent_spawned { agent = id; goal = within; _ } ->
        Option.fold ~none:t
          ~some:(fun (g : goal) -> goal within Fun.id { t with agents = t.agents @ [ { id; goal = within; turn = g.turn; phase = Spawned } ] })
          (Option.fold ~none:(List.find_opt (fun (g : goal) -> g.id = within) t.goals) ~some:(fun _ -> None) (goal_of id))
    | Agent_step { agent = id; description; _ } ->
        let stepped = agent id (fun a -> { a with phase = Working { step = description; at = event.ts } }) t in
        Option.fold ~none:stepped ~some:(fun within -> said within (Step { agent = id; text = description }) stepped) (goal_of id)
    | Agent_finished { agent = id; summary } ->
        let finished = agent id (fun a -> { a with phase = Settled }) t in
        Option.fold ~none:finished
          ~some:(fun within -> match String.trim summary with "" -> finished | summary -> said within (Summary summary) finished)
          (goal_of id)
    | Agent_failed { agent = id; _ } | Agent_faulted { agent = id; _ } -> agent id (fun a -> { a with phase = Settled }) t
    | Agent_stopped { agent = id; _ } -> unwaited (fun (w : waiting) -> w.asker <> id) (agent id (fun a -> { a with phase = Settled }) t)
    | Decision_asked { decision; agent = asker; question; options; _ } ->
        Option.fold ~none:t
          ~some:(fun within -> goal within Fun.id { t with waiting = t.waiting @ [ { decision; asker; question; options; asked = event.ts } ] })
          (goal_of asker)
    | Decision_answered { decision; choice } ->
        Option.fold ~none:t
          ~some:(fun (w : waiting) ->
            let answered = unwaited (fun (other : waiting) -> other.decision <> decision) t in
            Option.fold ~none:answered ~some:(fun within -> said within (Words choice) answered) (goal_of w.asker))
          (List.find_opt (fun (w : waiting) -> w.decision = decision) t.waiting)
    | Widget_made { goal = id; widget; _ } -> said id (Made widget) t
    | Question_asked { question = asked; conversation; turn; _ } ->
        { t with questions = t.questions @ [ { asked; conversation; turn; since = event.ts; steps = []; answering = Pending } ] }
    | Question_step { question = id; description; _ } -> question id (fun q -> { q with steps = (event.ts, description) :: q.steps })
    | Question_answered { question = id; _ } | Question_failed { question = id; _ } -> question id (fun q -> { q with answering = Answered })
    | _ -> t
  in
  List.fold_left settle { goals = []; agents = []; waiting = []; questions = []; threads } events

let conversation (c : Chat.Conversation.t) = Protocol.Conversation_id (Chat.Ulid.to_string c.id)
let seconds (stamp : Chat.Stamp.t) = float_of_int stamp.time /. 1000.
let owned t (c : Chat.Conversation.t) = List.filter (fun (g : goal) -> g.owner = Some (conversation c)) t.goals
let own t = List.filter (fun (g : goal) -> not (List.exists (fun c -> g.owner = Some (conversation c)) t.threads)) t.goals

let goal_part t (g : goal) =
  let mine = List.filter (fun (a : agent) -> a.goal = g.id) t.agents in
  Option.fold
    ~none:
      (match g.course with
      | Ended { ending = Completed _ | No_work _; at } -> { state = Chat_done; at }
      | Ended { ending = Stopped; at } -> { state = Chat_idle; at }
      | Ended { at; _ } -> { state = Chat_failed; at }
      | Going ->
          List.fold_left
            (fun latest (a : agent) ->
              match (a.phase, latest) with
              | Working { at; _ }, { state = Chat_working { step = Some _ }; at = newest } when at < newest -> latest
              | Working { step; at }, _ -> { state = Chat_working { step = Some step }; at }
              | (Spawned | Settled), _ -> latest)
            { state = Chat_working { step = None }; at = g.touched }
            mine)
    ~some:(fun (w : waiting) -> { state = Chat_needs_you { decision = w.decision; question = w.question; options = w.options }; at = w.asked })
    (List.find_opt (fun (w : waiting) -> List.exists (fun (a : agent) -> a.id = w.asker) mine) t.waiting)

let thread_standing t (c : Chat.Conversation.t) =
  let own_part =
    match List.find_opt (fun (q : question) -> q.conversation = Some (conversation c) && q.answering = Pending) (List.rev t.questions) with
    | Some q ->
        Option.fold
          ~none:{ state = Chat_working { step = None }; at = q.since }
          ~some:(fun (at, step) -> { state = Chat_working { step = Some step }; at })
          (List.nth_opt q.steps 0)
    | None ->
        Option.fold ~none:{ state = Chat_idle; at = seconds c.started }
          ~some:(fun (turn : Chat.Conversation.turn) ->
            { state = (match turn.turn with Answered _ -> Chat_done | Unanswered _ -> Chat_failed | Said _ -> Chat_idle); at = seconds turn.stamp })
          (List.nth_opt (List.rev c.turns) 0)
  in
  let parts = own_part :: List.map (goal_part t) (owned t c) in
  let pick better = List.fold_left (fun held part -> match held with Some kept when not (better part kept) -> held | Some _ | None -> Some part) None in
  let earliest = pick (fun part kept -> part.at < kept.at) and newest = pick (fun part kept -> part.at > kept.at) in
  let needing = List.filter (fun part -> match part.state with Protocol.Chat_needs_you _ -> true | Chat_working _ | Chat_done | Chat_failed | Chat_idle -> false) parts in
  let working = List.filter (fun part -> match part.state with Protocol.Chat_working _ -> true | Chat_needs_you _ | Chat_done | Chat_failed | Chat_idle -> false) parts in
  Option.value ~default:own_part (List.find_map Fun.id [ earliest needing; newest working; newest parts ])

let rows t =
  List.map snd
    (List.stable_sort
       (fun (one, _) (other, _) -> Float.compare other one)
       (List.map
          (fun (c : Chat.Conversation.t) ->
            let { state; at } = thread_standing t c in
            (Float.max at (seconds c.updated), ({ session = Thread_session { conversation = conversation c }; title = c.title; state } : Protocol.chat_row)))
          t.threads
       @ List.map
           (fun (g : goal) ->
             let { state; at } = goal_part t g in
             (Float.max at g.touched, ({ session = Goal_session { goal = g.id }; title = g.text; state } : Protocol.chat_row)))
           (own t)))

let shown t session =
  let goal_entries (g : goal) =
    let current id (item : item) =
      g.course = Going
      && List.exists (fun (a : agent) -> a.id = id && match a.phase with Working { at; _ } -> at = item.at | Spawned | Settled -> false) t.agents
    in
    List.filter_map
      (fun (item : item) ->
        Option.map
          (fun entry -> (item.at, entry))
          (match item.said with
          | Words text -> Some (Protocol.Chat_said { text })
          | Step { agent = id; _ } when current id item -> None
          | Step { text; _ } -> Some (Chat_steps { steps = [ text ] })
          | Summary text -> Some (Chat_answered { text })
          | Made widget -> Some (Chat_made { widget })))
      (List.rev g.items)
  in
  let thread_entries (c : Chat.Conversation.t) =
    List.concat_map
      (fun (turn : Chat.Conversation.turn) ->
        let at = seconds turn.stamp in
        match turn.turn with
        | Said { text; _ } ->
            (at, Protocol.Chat_said { text })
            :: Option.fold ~none:[]
                 ~some:(fun (q : question) -> match List.rev_map snd q.steps with [] -> [] | steps -> [ (at, Protocol.Chat_steps { steps }) ])
                 (List.find_opt (fun (q : question) -> q.turn = Some (Chat.Ulid.to_string turn.id) && q.answering = Answered) t.questions)
        | Answered { text; _ } -> [ (at, Chat_answered { text }) ]
        | Unanswered { fault; _ } -> [ (at, Chat_unanswered { fault }) ])
      c.turns
  in
  let gathered entries =
    List.rev
      (List.fold_left
         (fun kept (_, entry) ->
           match (entry, kept) with
           | Protocol.Chat_steps { steps }, Protocol.Chat_steps { steps = before } :: rest -> Protocol.Chat_steps { steps = before @ steps } :: rest
           | entry, kept -> entry :: kept)
         []
         (List.stable_sort (fun (one, _) (other, _) -> Float.compare one other) entries))
  in
  match (session : Protocol.session_ref) with
  | Thread_session { conversation = id } ->
      Option.map
        (fun c ->
          let { state; _ } = thread_standing t c in
          ({ session; title = c.title; state; entries = gathered (thread_entries c @ List.concat_map goal_entries (owned t c)) } : Protocol.chat_thread))
        (List.find_opt (fun c -> conversation c = id) t.threads)
  | Goal_session { goal = id } ->
      Option.map
        (fun (g : goal) ->
          let { state; _ } = goal_part t g in
          ({ session; title = g.text; state; entries = gathered (goal_entries g) } : Protocol.chat_thread))
        (List.find_opt (fun (g : goal) -> g.id = id) (own t))
