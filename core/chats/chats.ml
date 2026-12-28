(** What a goal's thread holds, in the order it happened. *)
type said =
  | Words of { text : string; attachments : Protocol.chat_attachment list; by : Protocol.steerer option }
      (** The person's words: the goal, a follow-up, an answer to a decision; the files that came with them; who wrote them. *)
  | Step of { agent : Protocol.agent_id; text : string }
  | Acted of Protocol.chat_action
  | Message of { agent : Protocol.agent_id; model_turn : int; text : string }
  | Summary of string  (** What an agent said when it finished. *)
  | Asked of { question : string; command : string option }  (** A question an agent put to the person, kept once it is answered. *)
  | Failure of { said : string; report : string option }
  | Paused of { spent : int; budget : int }  (** The goal used its budget and waits for the person to continue it. *)
  | Workspaces of { project : string; choices : Protocol.workspace_choice list; direct : string option }
  | Edited of Protocol.diff_id
  | Made of { widget : Protocol.widget_id; title : string option }

(** One thing of a goal's thread, when it happened and the turn of the session it came in. *)
type item = { at : float; turn : int; said : said }

(** How far an agent got. *)
type phase = Spawned | Working of { step : string; at : float } | Settled

type speaker = Planner | Agent
type agent = { id : Protocol.agent_id; goal : Protocol.goal_id; turn : int; phase : phase; speaker : speaker }

(** What an agent waits on the person for: a decision, their yes to run its commands in a folder not trusted yet, or to
    reach a capability. *)
type wanted =
  | Decision of { question : string; options : string list; command : string option }
  | Run of { commands : string list; folder : string }
  | Capability of { capability : Protocol.turn_capability; why : string; command : string option }  (** A capability the turn lacks, and what for. *)

(** What an agent waits on, by the id it was asked under. *)
type waiting = { decision : Protocol.decision_id; asker : Protocol.agent_id; wanted : wanted; asked : float }

(** Whether a goal is still going on. *)
type course = Going | Ended of { ending : Protocol.goal_ending; at : float }

type goal = {
  id : Protocol.goal_id;
  text : string;
  owner : Protocol.conversation_id option;  (** The Ask thread it was started from. *)
  course : course;
  turn : int;
  items : item list;  (** Newest first. *)
  models : (int * float * string) list;  (** Turn, time, and model of each completed model reply, newest first. *)
  touched : float;
}

(** Whether a read-only question is still being answered. *)
type answering = Pending | Answered | Failed

type widget_state = Drawn | Undone of string
type made_widget = { widget : Protocol.widget_id; title : string; previous : string option; at : float; state : widget_state }

(** A question of an Ask thread, as the log tells it. *)
type consent_outcome =
  | Allowed_once [@name "Allowed once"]
  | Allowed [@name "Allowed"]
  | Declined [@name "Denied"]
  | Revoked [@name "Access revoked"]
[@@deriving to_json] [@@compact_variants]

type observation = Progress of string | Called of Protocol.chat_action | Public of { item : string option; text : string }

type helper = { begun : Protocol.helper_begun; since : float; did : observation list;  (** Newest first. *) course : helper_course }

(** Whether a helper still works, or how its turn ended and when. *)
and helper_course = Helping | Helped of { at : float; ending : (string, Protocol.question_fault) result }

type question = {
  asked : Protocol.question_id;
  conversation : Protocol.conversation_id option;
  turn : string option;  (** The turn of the thread that asks it. *)
  since : float;
  observations : (float * observation) list;  (** Newest first, with public text kept where its first words arrived. *)
  read : (float * string) list;  (** The files it read, newest first. *)
  edited : (float * Protocol.diff_id) list;  (** The diffs its own session wrote into the checkout, newest first. *)
  widgets : made_widget list;
  consents : Protocol.chat_consent list;
  plan : Shown_plan.t option;  (** The plan its agent shows for it. *)
  preview : Protocol.chat_widget_preview option;
  helpers : (float * helper list) list;  (** Those its agent started, together at a time, the oldest first. *)
  wants : wanting list;  (** The capabilities it asked the person for, not answered yet, the oldest first. *)
  answering : answering;
}

(** Who in a question asks: its own agent, or a helper of it. *)
and asking = Its_agent | Its_helper of { helper : Protocol.question_id; name : string }

(** A capability a question asked for: under which id, what, why, and when. *)
and wanting = { by : asking; ask : Protocol.decision_id; capability : Protocol.turn_capability; why : string; command : string option; at : float }

(** A capability a room's agent asked for in its lane turn, not answered yet. *)
type room_want = { room : Protocol.conversation_id; agent : string; name : string; wanting : wanting }

module Delivery = struct
  type phase = Pending | Dispatching | Failed of { at : float; reason : string }
  type message = {
    number : int;
    chat : Protocol.session_ref;
    by : Protocol.steerer;
    text : string;
    attachments : Protocol.chat_attachment list;
    phase : phase;
  }

  let raising ~by number items : Protocol.body list option =
    Option.bind (List.find_opt (fun item -> item.number = number && item.phase = Pending) items) (fun moving ->
        let rec seek = function
          | above :: next :: _ when next.number = number ->
              Some
                [
                  Protocol.Chat_queue_finished { number; failure = None; withdrawn = Some by };
                  Chat_queued
                    {
                      chat = moving.chat;
                      by = moving.by;
                      text = moving.text;
                      attachments = (match moving.attachments with [] -> None | _ :: _ -> Some moving.attachments);
                      before = Some above.number;
                    };
                ]
          | _ :: rest -> seek rest
          | [] -> None
        in
        seek (List.filter (fun item -> item.chat = moving.chat && item.phase = Pending) items))

  let removing ~by number items : Protocol.body list option =
    Option.map
      (fun _ -> [ Protocol.Chat_queue_finished { number; failure = None; withdrawn = Some by } ])
      (List.find_opt (fun item -> item.number = number && item.phase = Pending) items)

  let of_events events =
    List.fold_left
      (fun items (event : Protocol.event) ->
        match event.body with
        | Chat_queued { chat; by; text; attachments; before } ->
            let item = { number = event.seq; chat; by; text; attachments = Option.value ~default:[] attachments; phase = Pending } in
            Option.fold ~none:(items @ [ item ])
              ~some:(fun at -> List.filteri (fun index _ -> index < at) items @ (item :: List.filteri (fun index _ -> index >= at) items))
              (Option.bind before (fun ahead -> List.find_index (fun (other : message) -> other.number = ahead) items))
        | Chat_queue_started { number } ->
            List.map (fun item -> match item.phase with Pending when item.number = number -> { item with phase = Dispatching } | _ -> item) items
        | Chat_queue_finished { number; failure; _ } ->
            List.filter_map
              (fun item ->
                if item.number <> number then Some item
                else Option.map (fun reason -> { item with phase = Failed { at = event.ts; reason } }) failure)
              items
        | _ -> items)
      [] events
end

type t = {
  goals : goal list;
  agents : agent list;
  waiting : waiting list;
  questions : question list;
  threads : Chat.Conversation.t list;
  unlisted : Protocol.conversation_id list;  (** Threads the list does not show: archived, deleted or hidden. *)
  delivery : Delivery.message list;
  rooms : Lanes.Room.rooms;
  room_wants : room_want list;
  grooms : (float * Protocol.groom) list;  (** Oldest first, with when each came up. *)
}

(** A part of a chat's standing: the state, and when it came to be. *)
type part = { state : Protocol.chat_state; at : float }

let conversation (c : Chat.Conversation.t) = Protocol.Conversation_id (Chat.Ulid.to_string c.id)

let of_events events threads =
  let listed, unlisted =
    List.partition
      (fun (c : Chat.Conversation.t) -> match (c.fate, c.shelf) with Live, Active -> true | (Live | Deleted | Hidden), (Active | Archived) -> false)
      threads
  in
  let settle t (event : Protocol.event) =
    let goal id change t = { t with goals = List.map (fun (g : goal) -> if g.id = id then change { g with touched = event.ts } else g) t.goals } in
    let agent id change t = { t with agents = List.map (fun (a : agent) -> if a.id = id then change a else a) t.agents } in
    let said id said = goal id (fun g -> { g with items = { at = event.ts; turn = g.turn; said } :: g.items }) in
    let goal_of id = Option.map (fun (a : agent) -> a.goal) (List.find_opt (fun (a : agent) -> a.id = id) t.agents) in
    let question id change = { t with questions = List.map (fun (q : question) -> if q.asked = id then change q else q) t.questions } in
    let helped id =
      List.find_map
        (fun (q : question) ->
          Option.map (fun (helper : helper) -> (q.asked, helper)) (List.find_opt (fun (helper : helper) -> helper.begun.helper = id) (List.concat_map snd q.helpers)))
        t.questions
    in
    let helping id change =
      question
        (Option.fold ~none:id ~some:fst (helped id))
        (fun q ->
          { q with helpers = List.map (fun (at, crew) -> (at, List.map (fun (helper : helper) -> if helper.begun.helper = id then change helper else helper) crew)) q.helpers })
    in
    let over id ending t =
      Option.fold (helped id) ~none:t
        ~some:(fun (asked, _) ->
          let ended (helper : helper) =
            match helper.course with Helping when helper.begun.helper = id -> { helper with course = Helped { at = event.ts; ending } } | Helping | Helped _ -> helper
          in
          let mine (wanting : wanting) = match wanting.by with Its_helper { helper; _ } -> helper = id | Its_agent -> false in
          {
            t with
            questions =
              List.map
                (fun (q : question) ->
                  if q.asked = asked then
                    { q with helpers = List.map (fun (at, crew) -> (at, List.map ended crew)) q.helpers; wants = List.filter (Fun.negate mine) q.wants }
                  else q)
                t.questions;
          })
    in
    let unwaited keep t = { t with waiting = List.filter keep t.waiting } in
    match event.body with
    | Goal_created { goal = id; _ } when List.exists (fun (g : goal) -> g.id = id) t.goals -> t
    | Goal_created { goal = id; text } ->
        {
          t with
          goals =
            t.goals
            @ [ { id; text; owner = None; course = Going; turn = 0; items = [ { at = event.ts; turn = 0; said = Words { text; attachments = []; by = None } } ]; models = []; touched = event.ts } ];
        }
    | Goal_contexted { goal = id; items } ->
        let started_from =
          List.find_map (fun (item : Protocol.context_item) -> match item.source with Of_conversation { conversation } -> Some conversation | _ -> None) items
        in
        let attached = Assist.Context.attachments items in
        let first (item : item) =
          match (item.turn, item.said) with
          | 0, Words words -> { item with said = Words { words with attachments = words.attachments @ attached } }
          | _ -> item
        in
        goal id (fun g -> { g with owner = Option.fold ~none:started_from ~some:Option.some g.owner; items = List.map first g.items }) t
    | Goal_asked { goal = id; by; name } ->
        let first (item : item) =
          match (item.turn, item.said) with
          | 0, Words ({ by = None; _ } as words) -> { item with said = Words { words with by = Some { person = by; name } } }
          | _ -> item
        in
        goal id (fun g -> { g with items = List.map first g.items }) t
    | Goal_followed { goal = id; turn; text; by; _ } -> said id (Words { text; attachments = []; by }) (goal id (fun g -> { g with course = Going; turn }) t)
    | Wheel_interjected { goal = id; text; source = Spoken; by; _ } -> said id (Words { text; attachments = []; by = Some by }) t
    | Goal_rewound { goal = id; turn } ->
        let dropped (a : agent) = a.goal = id && a.turn = turn in
        let rewound =
          goal id
            (fun g ->
              {
                g with
                items = List.filter (fun (item : item) -> item.turn <> turn) g.items;
                models = List.filter (fun (number, _, _) -> number <> turn) g.models;
              })
            t
        in
        unwaited
          (fun (w : waiting) -> not (List.exists (fun (a : agent) -> a.id = w.asker && dropped a) t.agents))
          { rewound with agents = List.filter (fun (a : agent) -> not (dropped a)) rewound.agents }
    | Goal_budget_raised { goal = id; _ } ->
        goal id (fun g -> { g with course = Going; items = List.filter (fun (item : item) -> match item.said with Paused _ -> false | _ -> true) g.items }) t
    | Goal_ended { goal = id; ending } ->
        let ended = goal id (fun g -> { g with course = Ended { ending; at = event.ts } }) t in
        let described =
          match ending with
          | Stopped -> said id (Summary "Request stopped.") ended
          | Over_budget { spent; budget; _ } -> said id (Paused { spent; budget }) ended
          | Plan_failed | Plan_empty | Plan_unreadable _ ->
              if List.exists (fun (g : goal) -> g.id = id && List.exists (fun (item : item) -> item.turn = g.turn && match item.said with Failure _ -> true | _ -> false) g.items) ended.goals then
                ended
              else
                let reason =
                  match ending with
                  | Plan_unreadable _ -> "TeaIDE received an action it could not read. You can send the request again."
                  | Plan_empty -> "The model returned an empty plan. You can send the request again."
                  | _ -> "The planner ended without an actionable answer. You can send the request again."
                in
                said id (Failure { said = reason; report = None }) ended
          | Plan_unanswered { said = words } ->
              if List.exists (fun (g : goal) -> g.id = id && List.exists (fun (item : item) -> item.turn = g.turn && match item.said with Message _ -> true | _ -> false) g.items) ended.goals then
                ended
              else said id (Summary words) ended
          | Toolchain_missing { switch; missing } ->
              said id
                (Failure
                   { said = "The work did not start: this project's toolchain lacks libraries its build uses."; report = Some (Toolchain.remedy ~switch missing) })
                ended
          | _ -> ended
        in
        unwaited (fun (w : waiting) -> goal_of w.asker <> Some id) described
    | Agent_spawned { agent = id; goal = within; task; title; role; _ } ->
        let speaker =
          if role = None && task = Plan.Task.planner.brief && title = Some Plan.Task.planner.title then Planner else Agent
        in
        Option.fold ~none:t
          ~some:(fun (g : goal) -> goal within Fun.id { t with agents = t.agents @ [ { id; goal = within; turn = g.turn; phase = Spawned; speaker } ] })
          (Option.fold ~none:(List.find_opt (fun (g : goal) -> g.id = within) t.goals) ~some:(fun _ -> None) (goal_of id))
    | Agent_step { agent = id; description; _ } ->
        let stepped = agent id (fun a -> { a with phase = Working { step = description; at = event.ts } }) t in
        Option.fold ~none:stepped ~some:(fun within -> said within (Step { agent = id; text = description }) stepped) (goal_of id)
    | Agent_acted { agent = id; action } -> Option.fold ~none:t ~some:(fun within -> said within (Acted action) t) (goal_of id)
    | Agent_message { agent = id; turn = model_turn; text } ->
        Option.fold ~none:t
          ~some:(fun within ->
            goal within
              (fun g ->
                let same item =
                  match item.said with
                  | Message current when current.agent = id && current.model_turn = model_turn -> Some item
                  | _ -> None
                in
                let message = Message { agent = id; model_turn; text } in
                let items =
                  match List.find_map same g.items with
                  | Some prior -> List.map (fun item -> match same item with Some _ -> { prior with said = message } | None -> item) g.items
                  | None -> { at = event.ts; turn = g.turn; said = message } :: g.items
                in
                { g with items })
              t)
          (goal_of id)
    | Budget_tick { agent = id; model = Some model; output_tokens; step; _ } when output_tokens > 0 && step <> Some Critic_turn ->
        Option.fold ~none:t
          ~some:(fun (a : agent) ->
            let record (g : goal) =
              if g.id <> a.goal then g
              else
                let models = List.filter (fun (turn, _, _) -> turn <> a.turn) g.models in
                { g with models = (a.turn, event.ts, model) :: models }
            in
            { t with goals = List.map record t.goals })
          (List.find_opt (fun (a : agent) -> a.id = id) t.agents)
    | Agent_finished { agent = id; summary } ->
        let finished = agent id (fun a -> { a with phase = Settled }) t in
        let words =
          match List.find_map (fun (a : agent) -> if a.id = id then Some a.speaker else None) t.agents with
          | Some Planner -> (
              match Plan.read summary with
              | Ok (Plan.No_work reason) -> Some reason
              | Ok (One task | Workspace { task; _ }) -> Some task.title
              | Ok (Split _ as plan) ->
                  Some (String.concat "\n" (List.map (fun (task : Plan.Task.t) -> "- " ^ task.title) (Plan.tasks plan)))
              | Ok (Ambiguous _ | Navigate _) | Error _ -> None)
          | Some Agent | None -> (match String.trim summary with "" -> None | summary -> Some summary)
        in
        let reply summary (g : goal) =
          let rec streamed = function
            | ({ said = Message { agent; text; _ }; _ } as item : item) :: rest when agent = id ->
                Option.bind (Plan.public_message summary) (fun head -> match head = text with true -> Some ({ item with said = Summary summary } :: rest) | false -> None)
            | item :: rest -> Option.map (List.cons item) (streamed rest)
            | [] -> None
          in
          { g with items = Option.value ~default:({ at = event.ts; turn = g.turn; said = Summary summary } :: g.items) (streamed g.items) }
        in
        Option.fold ~none:finished ~some:(fun (within, summary) -> goal within (reply summary) finished)
          (Option.bind (goal_of id) (fun within -> Option.map (fun summary -> (within, summary)) words))
    | Agent_failed { agent = id; reason; report } ->
        let failed = unwaited (fun (w : waiting) -> w.asker <> id) (agent id (fun a -> { a with phase = Settled }) t) in
        Option.fold ~none:failed ~some:(fun within -> said within (Failure { said = (Widgets.Fault.of_reason reason).said; report }) failed) (goal_of id)
    | Agent_faulted { agent = id; fault } ->
        let failed = unwaited (fun (w : waiting) -> w.asker <> id) (agent id (fun a -> { a with phase = Settled }) t) in
        Option.fold ~none:failed ~some:(fun within -> said within (Failure { said = (Widgets.Fault.of_fault fault).said; report = None }) failed) (goal_of id)
    | Agent_stopped { agent = id; _ } -> unwaited (fun (w : waiting) -> w.asker <> id) (agent id (fun a -> { a with phase = Settled }) t)
    | Decision_asked { decision; agent = asker; question; options; command; _ } ->
        Option.fold ~none:t
          ~some:(fun within -> goal within Fun.id { t with waiting = t.waiting @ [ { decision; asker; wanted = Decision { question; options; command }; asked = event.ts } ] })
          (goal_of asker)
    | Run_asked { ask; agent = asker; commands; folder } ->
        Option.fold ~none:t
          ~some:(fun within ->
            let asked = Option.value ~default:event.ts (List.find_map (fun (w : waiting) -> if w.decision = ask then Some w.asked else None) t.waiting) in
            goal within Fun.id
              { t with waiting = List.filter (fun (w : waiting) -> w.decision <> ask) t.waiting @ [ { decision = ask; asker; wanted = Run { commands; folder }; asked } ] })
          (goal_of asker)
    | Run_answered { ask; _ } -> unwaited (fun (w : waiting) -> w.decision <> ask) t
    | Capability_asked { ask; asker = Asked_by_agent { agent = asker }; capability; why; command } ->
        Option.fold ~none:t
          ~some:(fun within -> goal within Fun.id { t with waiting = t.waiting @ [ { decision = ask; asker; wanted = Capability { capability; why; command }; asked = event.ts } ] })
          (goal_of asker)
    | Capability_asked { ask; asker = Asked_by_question { question = id }; capability; why; command } ->
        let within, by =
          Option.fold (helped id) ~none:(id, Its_agent) ~some:(fun (asked, (helper : helper)) -> (asked, Its_helper { helper = id; name = helper.begun.name }))
        in
        question within (fun q -> { q with wants = q.wants @ [ { by; ask; capability; why; command; at = event.ts } ] })
    | Capability_asked { ask; asker = Asked_by_room { conversation = room; agent; name }; capability; why; command } ->
        { t with room_wants = t.room_wants @ [ { room; agent; name; wanting = { by = Its_agent; ask; capability; why; command; at = event.ts } } ] }
    | Room_turn_ended { conversation = room; agent; _ } -> { t with room_wants = List.filter (fun want -> want.room <> room || want.agent <> agent) t.room_wants }
    | Capability_answered { ask; _ } ->
        let answered = unwaited (fun (w : waiting) -> w.decision <> ask) t in
        {
          answered with
          room_wants = List.filter (fun want -> want.wanting.ask <> ask) answered.room_wants;
          questions =
            List.map
              (fun (q : question) -> { q with wants = List.filter (fun (wanting : wanting) -> wanting.ask <> ask) q.wants })
              answered.questions;
        }
    | Decision_answered { decision; choice; by } ->
        Option.fold ~none:t
          ~some:(fun (w : waiting) ->
            let answered = unwaited (fun (other : waiting) -> other.decision <> decision) t in
            Option.fold ~none:answered
              ~some:(fun within ->
                let kept =
                  match w.wanted with
                  | Decision { question; command; _ } -> goal within (fun g -> { g with items = { at = w.asked; turn = g.turn; said = Asked { question; command } } :: g.items }) answered
                  | Run _ | Capability _ -> answered
                in
                said within (Words { text = choice; attachments = []; by }) kept)
              (goal_of w.asker))
          (List.find_opt (fun (w : waiting) -> w.decision = decision) t.waiting)
    | Workspace_suggested { goal; project; choices; direct } -> said goal (Workspaces { project; choices; direct }) t
    | Diff_staged { diff; author = By_agent id; hunks = _ :: _; _ } ->
        Option.fold ~none:t ~some:(fun within -> said within (Edited diff) t) (goal_of id)
    | Diff_staged { diff; author = By_question id; hunks = _ :: _; _ } -> question (Option.fold ~none:id ~some:fst (helped id)) (fun q -> { q with edited = (event.ts, diff) :: q.edited })
    | Widget_made { goal = id; widget = Widget_id name as widget; source; _ } ->
        let made = Made { widget; title = Some (Option.fold ~none:(Widgets.Layer.worded name) ~some:(Widgets.Layer.title ~name) source) } in
        goal id
          (fun g ->
            match List.exists (fun (item : item) -> match item.said with Made shown -> item.turn = g.turn && shown.widget = widget | _ -> false) g.items with
            | true -> { g with items = List.map (fun (item : item) -> match item.said with Made shown when item.turn = g.turn && shown.widget = widget -> { item with said = made } | _ -> item) g.items }
            | false -> { g with items = { at = event.ts; turn = g.turn; said = made } :: g.items })
          t
    | Widget_failed { widget; _ } ->
        {
          t with
          goals =
            List.map
              (fun (g : goal) ->
                match g.course with
                | Going -> { g with items = List.filter (fun (item : item) -> match item.said with Made shown -> item.turn <> g.turn || shown.widget <> widget | _ -> true) g.items }
                | Ended _ -> g)
              t.goals;
        }
    | Question_asked { question = asked; conversation; turn; _ } ->
        { t with questions = t.questions @ [ { asked; conversation; turn; since = event.ts; observations = []; read = []; edited = []; widgets = []; consents = []; helpers = []; plan = None; preview = None; wants = []; answering = Pending } ] }
    | Consent_asked { consent; asker; call; steered; reach; said; control; binds; question = Some id } ->
        question (Option.fold ~none:id ~some:fst (helped id)) (fun q ->
            { q with consents = q.consents @ [ { Protocol.consent; asker; call; steered; reach; said; control; binds; since = event.ts } ] })
    | Consent_answered { consent; grant; _ } ->
        let settled (q : question) =
          let describes (asked : Protocol.chat_consent) = asked.consent = consent in
          Option.fold ~none:q
            ~some:(fun asked ->
              let decision =
                Derived.Word.said consent_outcome_to_json
                  (match grant with Once -> Allowed_once | Always -> Allowed | Deny -> Declined | Grant_revoked -> Revoked)
              in
              let text = Option.fold ~none:decision ~some:(fun request -> decision ^ " · " ^ request) asked.Protocol.said in
              { q with consents = List.filter (Fun.negate describes) q.consents; observations = (event.ts, Progress text) :: q.observations })
            (List.find_opt describes q.consents)
        in
        { t with questions = List.map settled t.questions }
    | Question_helped { question = id; helpers } ->
        question id (fun q ->
            { q with helpers = q.helpers @ [ (event.ts, List.map (fun begun -> { begun; since = event.ts; did = []; course = Helping }) helpers) ] })
    | (Question_step { question = id; _ } | Question_acted { question = id; _ }) when Option.is_some (helped id) ->
        let did = match event.body with Question_acted { action; _ } -> Called action | Question_step { description; _ } -> Progress description | _ -> Progress "" in
        helping id (fun helper -> { helper with did = did :: helper.did })
    | Question_step { question = id; description; _ } -> question id (fun q -> { q with observations = (event.ts, Progress description) :: q.observations })
    | Question_touched { question = id; read } -> question id (fun q -> { q with read = List.rev_map (fun path -> (event.ts, path)) read @ q.read })
    | Question_message { question = id; text; item } ->
        question id (fun q ->
            let matching =
              match item with
              | Some _ -> List.find_opt (function _, Public previous -> previous.item = item | _, (Progress _ | Called _) -> false) q.observations
              | None ->
                  Option.bind (List.find_opt (function _, Public _ -> true | _, (Progress _ | Called _) -> false) q.observations) (function
                    | (_, Public previous) as found when Option.is_none previous.item && String.starts_with ~prefix:previous.text text -> Some found
                    | _ -> None)
            in
            let update = Public { item; text } in
            let observations =
              match matching with
              | None -> (event.ts, update) :: q.observations
              | Some known -> List.map (fun ((at, _) as observed) -> if observed = known then (at, update) else observed) q.observations
            in
            { q with observations })
    | Question_planned { question = id; steps } -> question id (fun q -> { q with plan = Some (Shown_plan.told ~at:event.ts steps q.plan) })
    | Question_acted { question = id; action } -> question id (fun q -> { q with observations = (event.ts, Called action) :: q.observations })
    | Question_widget { question = id; widget = (Widget_id name as widget); previous; source } ->
        let title = Widgets.Layer.title ~name source in
        { t with questions =
            List.map (fun (q : question) ->
                let widgets = List.filter (fun made -> made.widget <> widget) q.widgets in
                { q with widgets = if q.asked = id then { widget; title; previous; at = event.ts; state = Drawn } :: widgets else widgets })
              t.questions }
    | Question_widget_preview { preview } -> question preview.question (fun q -> { q with preview = Some preview })
    | Question_widget_undone { question = id; widget } ->
        question id (fun q ->
            { q with widgets =
                List.map
                  (fun made ->
                    if made.widget <> widget then made
                    else
                      let text = made.title ^ Option.fold ~none:" removed." ~some:(fun _ -> " restored.") made.previous in
                      { made with state = Undone text })
                  q.widgets })
    | Question_answered { question = id; answer; _ } -> over id (Ok answer) (question id (fun q -> { q with answering = Answered }))
    | Question_failed { question = id; fault } -> over id (Error fault) (question id (fun q -> { q with answering = Failed }))
    | _ -> t
  in
  List.fold_left settle { goals = []; agents = []; waiting = []; questions = []; threads = listed; unlisted = List.map conversation unlisted; delivery = Delivery.of_events events; rooms = Lanes.Room.of_events events; room_wants = []; grooms = Groom.of_events events } events

let seconds (stamp : Chat.Stamp.t) = Duration.to_seconds (Duration.of_ms stamp.time)
let owned t (c : Chat.Conversation.t) = List.filter (fun (g : goal) -> g.owner = Some (conversation c)) t.goals

(** Where a picked thread's later words go (docs/home.md, Chats). *)
type destination = Steer of Protocol.goal_id | Answer

let said (c : Chat.Conversation.t) = List.filter_map (fun (turn : Chat.Conversation.turn) -> match turn.turn with Said { text; _ } -> Some text | Answered _ | Unanswered _ | Moved _ | Acted _ -> None) c.turns

let last t conversation = List.find_opt (fun (g : goal) -> g.owner = Some conversation) (List.rev t.goals)

let destination t conversation =
  match last t conversation with Some { id; course = Going; _ } -> Steer id | Some { course = Ended _; _ } | None -> Answer

let continued t conversation =
  Option.bind (last t conversation) (fun (g : goal) -> match g.course with Ended { ending = Stopped; _ } -> None | Going | Ended _ -> Some g.id)

let own t =
  let threads = List.map conversation t.threads @ t.unlisted in
  List.filter (fun (g : goal) -> Option.is_none (Option.bind g.owner (fun owner -> List.find_opt (( = ) owner) threads))) t.goals

type working = Goal of Protocol.goal_id | Question of Protocol.question_id

let working t (session : Protocol.session_ref) =
  let going held = List.filter_map (fun (g : goal) -> match g.course with Going when held g -> Some (Goal g.id) | Going | Ended _ -> None) t.goals in
  match session with
  | Goal_session { goal } -> going (fun g -> g.id = goal)
  | Thread_session { conversation } ->
      going (fun g -> g.owner = Some conversation)
      @ List.filter_map
          (fun (q : question) -> match q.answering with Pending when q.conversation = Some conversation -> Some (Question q.asked) | Pending | Answered | Failed -> None)
          t.questions

let going t =
  List.filter_map (fun (g : goal) -> match g.course with Going -> Some (Goal g.id) | Ended _ -> None) t.goals
  @ List.filter_map (fun (q : question) -> match q.answering with Pending -> Some (Question q.asked) | Answered | Failed -> None) t.questions

let goal_part t (g : goal) =
  let mine = List.filter (fun (a : agent) -> a.goal = g.id) t.agents in
  Option.fold
    ~none:
      (match g.course with
      | Ended { ending = Completed { merged = 0 }; at }
        when List.exists (fun (item : item) -> item.turn = g.turn && match item.said with Failure _ -> true | _ -> false) g.items ->
          { state = Chat_failed; at }
      | Ended { ending = Completed _ | No_work _; at } -> { state = Chat_done; at }
      | Ended { ending = Stopped | Over_budget _; at } -> { state = Chat_idle; at }
      | Ended { at; _ } -> { state = Chat_failed; at }
      | Going ->
          let live (a : agent) step at =
            Option.value ~default:step
              (List.find_map
                 (fun (item : item) ->
                   match item.said with Message said when said.agent = a.id && (said.text = step || item.at > at) -> Some "Working" | _ -> None)
                 g.items)
          in
          List.fold_left
            (fun latest (a : agent) ->
              match (a.phase, latest) with
              | Working { at; _ }, { state = Chat_working { step = Some _; _ }; at = newest } when at < newest -> latest
              | Working { step; at }, _ ->
                  let since = List.fold_left (fun since (item : item) -> Float.max since item.at) at g.items in
                  { state = Chat_working { step = Some (live a step at); question = None; goal = Some g.id; since = Some since }; at }
              | (Spawned | Settled), _ -> latest)
            { state = Chat_working { step = None; question = None; goal = Some g.id; since = Some g.touched }; at = g.touched }
            mine)
    ~some:(fun (w : waiting) ->
      {
        state =
          (match w.wanted with
          | Decision { question; options; command } -> Chat_needs_you { decision = w.decision; question; options; command }
          | Run { commands; folder } -> Chat_needs_run { ask = w.decision; commands; folder }
          | Capability { capability; why; command } -> Chat_needs_capability { ask = w.decision; capability; why; asker = None; command });
        at = w.asked;
      })
    (List.find_opt (fun (w : waiting) -> List.exists (fun (a : agent) -> a.id = w.asker) mine) t.waiting)

let latest_progress q = List.find_map (function at, Progress text -> Some (at, text) | _, (Called _ | Public _) -> None) q.observations

let thread_standing t (c : Chat.Conversation.t) =
  let own_part =
    match List.find_opt (fun (q : question) -> q.conversation = Some (conversation c) && q.answering = Pending) (List.rev t.questions) with
    | Some q ->
        let working =
          Option.fold
            ~none:{ state = Chat_working { step = None; question = Some q.asked; goal = None; since = Some q.since }; at = q.since }
            ~some:(fun (at, step) -> { state = Chat_working { step = Some step; question = Some q.asked; goal = None; since = Some at }; at })
            (latest_progress q)
        in
        Option.fold
          ~none:
            (Option.fold ~none:working
               ~some:(fun (consent : Protocol.chat_consent) ->
                 { state = Chat_needs_consent { consent = consent.consent; question = q.asked; since = consent.since }; at = consent.since })
               (List.nth_opt q.consents 0))
          ~some:(fun (wanting : wanting) -> { state = Chat_needs_capability { ask = wanting.ask; capability = wanting.capability; why = wanting.why; asker = (match wanting.by with Its_agent -> None | Its_helper { name; _ } -> Some name); command = wanting.command }; at = wanting.at })
          (List.nth_opt q.wants 0)
    | None ->
        let groom = List.find_opt (fun (_, (groom : Protocol.groom)) -> groom.conversation = conversation c) (List.rev t.grooms) in
        Option.fold ~none:{ state = Chat_idle; at = seconds c.started }
          ~some:(fun (turn : Chat.Conversation.turn) ->
            match (Option.map (fun (at, groom) -> (at, Groom.standing groom)) groom, turn.turn) with
            | Some (at, Under_way step), _ -> { state = Chat_working { step = Some step; question = None; goal = None; since = Some at }; at }
            | Some (at, Awaits_person), Said _ -> { state = Chat_done; at = Float.max at (seconds turn.stamp) }
            | (Some (_, (Awaits_person | Over)) | None), _ ->
            { state = (match turn.turn with Answered _ -> Chat_done | Unanswered { fault = Ask_stopped { cause = Person_stopped }; _ } | Said _ | Moved _ | Acted _ -> Chat_idle | Unanswered _ -> Chat_failed); at = seconds turn.stamp })
          (List.nth_opt (List.rev c.turns) 0)
  in
  let room_part =
    Option.bind (Lanes.Room.find t.rooms (conversation c)) (fun (room : Lanes.Room.t) ->
        Option.map
          (fun (work : Protocol.room_work) ->
            {
              state = Chat_working { step = (match work.step with "" -> None | step -> Some step); question = None; goal = None; since = None };
              at = Option.fold ~none:(seconds c.started) ~some:fst (List.nth_opt (List.rev room.lines) 0);
            })
          (List.nth_opt room.working 0))
  in
  let room_asks =
    List.map
      (fun want -> { state = Chat_needs_capability { ask = want.wanting.ask; capability = want.wanting.capability; why = want.wanting.why; asker = Some want.name; command = want.wanting.command }; at = want.wanting.at })
      (List.filter (fun want -> want.room = conversation c) t.room_wants)
  in
  let parts = (own_part :: Option.to_list room_part) @ room_asks @ List.map (goal_part t) (owned t c) in
  let pick better = List.fold_left (fun held part -> match held with Some kept when not (better part kept) -> held | Some _ | None -> Some part) None in
  let earliest = pick (fun part kept -> part.at < kept.at) and newest = pick (fun part kept -> part.at > kept.at) in
  let needing = List.filter (fun part -> match part.state with Protocol.Chat_needs_you _ | Chat_needs_run _ | Chat_needs_capability _ | Chat_needs_consent _ -> true | Chat_working _ | Chat_done | Chat_failed | Chat_idle -> false) parts in
  let working = List.filter (fun part -> match part.state with Protocol.Chat_working _ -> true | Chat_needs_you _ | Chat_needs_run _ | Chat_needs_capability _ | Chat_needs_consent _ | Chat_done | Chat_failed | Chat_idle -> false) parts in
  Option.value ~default:own_part (List.find_map Fun.id [ earliest needing; newest working; newest parts ])

let rows t =
  let goal_model (g : goal) = Option.map (fun (_, at, name) -> (at, name)) (List.nth_opt g.models 0) in
  let whole_minute at = Float.of_int (int_of_float at / 60 * 60) in
  List.map
    (fun (at, (row : Protocol.chat_row)) -> { row with touched = Some (whole_minute at) })
    (List.stable_sort
       (fun (one, _) (other, _) -> Float.compare other one)
       (List.map
          (fun (c : Chat.Conversation.t) ->
            let { state; at } = thread_standing t c in
            let answered =
              List.filter_map
                (fun (turn : Chat.Conversation.turn) ->
                  match (turn.author, turn.turn) with
                  | Assistant { model }, Answered _ -> Some (seconds turn.stamp, model)
                  | _ -> None)
                c.turns
            in
            let last_model =
              List.fold_left
                (fun latest (at, name) ->
                  match latest with Some (newer, _) when newer > at -> latest | _ -> Some (at, name))
                None (List.filter_map goal_model (owned t c) @ answered)
              |> Option.map snd
            in
            (Float.max at (seconds c.updated), ({ session = Thread_session { conversation = conversation c }; title = c.title; state; last_model; place = None; filing = None; origin = None; touched = None } : Protocol.chat_row)))
          t.threads
       @ List.map
           (fun (g : goal) ->
             let { state; at } = goal_part t g in
             let last_model = Option.map snd (goal_model g) in
             (Float.max at g.touched, ({ session = Goal_session { goal = g.id }; title = g.text; state; last_model; place = None; filing = None; origin = None; touched = None } : Protocol.chat_row)))
           (own t)))

let rounds steps =
  List.fold_left
    (fun kept step ->
      match List.mem_assoc step kept with
      | true -> List.map (fun (text, count) -> match text = step with true -> (text, count + 1) | false -> (text, count)) kept
      | false -> kept @ [ (step, 1) ])
    [] steps

(** Where an entry of a thread goes: the turn it opens, the turn it answers, or the turn under way at a time. *)
type placed = Opens of Chat.Ulid.t | Answers of Chat.Ulid.t | During of float

let shown t session =
  let queued, failures =
    List.fold_right
      (fun (item : Delivery.message) (queued, failures) ->
        if item.chat <> session then (queued, failures)
        else
          match item.phase with
          | Pending | Dispatching -> ({ Protocol.number = item.number; text = item.text; by = item.by } :: queued, failures)
          | Failed { at; reason } -> (queued, (at, Protocol.Chat_failed_reply { reason = reason ^ "\n\n" ^ item.text; report = None }) :: failures))
      t.delivery ([], [])
  in
  let queued = Some queued in
  let attached = function [] -> None | attachments -> Some attachments in
  let goal_entries (g : goal) =
    List.filter_map
      (fun (item : item) ->
        Option.map
          (fun entry -> (item, entry))
          (match item.said with
          | Words { text; attachments; by } -> Some (Protocol.Chat_said { text; attachments = attached attachments; by })
          | Step { agent; _ }
            when List.exists (fun (later : item) -> later.at > item.at && match later.said with Message said -> said.agent = agent | _ -> false) g.items ->
              None
          | Step { text; _ } -> Some (Chat_activity { steps = [ text ] })
          | Acted action -> Some (Chat_acted { action })
          | Message { text; _ } | Summary text -> Some (Chat_answered { text; worked = None })
          | Asked { question; command } -> Some (Chat_asked { question; command })
          | Failure { said; report } -> Some (Chat_failed_reply { reason = said; report })
          | Paused { spent; budget } -> Some (Chat_paused { goal = g.id; spent; budget; next = 2 * max spent budget })
          | Workspaces { project; choices; direct } -> Some (Chat_workspaces { project; choices; direct })
          | Edited diff -> Some (Chat_edited { diff })
          | Made { widget; title } -> Some (Chat_made { widget; title })))
      (List.rev g.items)
  in
  let thread_entries (c : Chat.Conversation.t) =
    List.concat_map
      (fun (turn : Chat.Conversation.turn) ->
        let at = seconds turn.stamp in
        match turn.turn with
        | Said { text; context } ->
            let by =
              match turn.author with
              | Chat.Author.Person { key; name; _ } -> Some { Protocol.person = key; name }
              | Assistant _ -> None
            in
            (at, Opens turn.id, Protocol.Chat_said { text; attachments = attached (Assist.Context.attachments context); by })
            :: List.map
                 (fun (at, entry) -> (at, Answers turn.id, entry))
                 (Option.fold ~none:[]
                    ~some:(fun (q : question) ->
                      let final =
                        match q.answering with
                        | Pending | Failed -> None
                        | Answered ->
                            let reply =
                              List.find_map
                                (fun (later : Chat.Conversation.turn) ->
                                  match later.turn with Answered { reply_to; text; _ } when reply_to = turn.id -> Some (String.trim text) | _ -> None)
                                c.turns
                            in
                            Option.bind reply (fun reply ->
                                Option.bind (List.find_opt (function _, Public _ -> true | _ -> false) q.observations)
                                  (function (_, Public { text; _ }) as record when String.trim text = reply -> Some record | _ -> None))
                      in
                      List.filter_map
                        (fun ((when_, observation) as record) ->
                          let at = Float.max when_ at in
                          match observation with
                          | Progress text -> Some (at, Protocol.Chat_activity { steps = [ text ] })
                          | Called action -> Some (at, Protocol.Chat_acted { action })
                          | Public _ when final = Some record -> None
                          | Public { text; _ } -> Some (at, Protocol.Chat_answered { text; worked = None }))
                        (List.rev q.observations)
                      @ Option.fold ~none:[]
                          ~some:(fun plan ->
                            match Shown_plan.lines ~over:(match q.answering with Pending -> `Going | Answered | Failed -> `Over) plan with
                            | [] -> []
                            | steps -> [ (Float.max (Shown_plan.since plan) at, Protocol.Chat_plan { steps }) ])
                          q.plan
                      @ List.map
                          (fun (began, crew) ->
                            let shown ({ begun; since; did; course } : helper) =
                              let latest = Option.value ~default:"Getting ready" (List.find_map (function Progress text -> Some text | Called _ | Public _ -> None) did) in
                              {
                                Protocol.helper = begun.helper;
                                name = begun.name;
                                model = begun.model;
                                brand = begun.brand;
                                since;
                                until = (match course with Helping -> None | Helped { at; _ } -> Some at);
                                did = List.rev (List.filter_map (function Called action -> Some action | Progress _ | Public _ -> None) did);
                                standing =
                                  (match course with
                                  | Helping -> Helper_works { doing = latest }
                                  | Helped { ending = Ok text; _ } -> Helper_answered { text }
                                  | Helped { ending = Error fault; _ } -> Helper_failed { fault });
                              }
                            in
                            (Float.max began at, Protocol.Chat_helped { helpers = List.map shown crew }))
                          q.helpers
                      @ List.rev_map (fun (at, diff) -> (Float.max at (seconds turn.stamp), Protocol.Chat_edited { diff })) q.edited
                      @ List.rev_map (fun (made : made_widget) ->
                          (Float.max made.at (seconds turn.stamp),
                           match made.state with
                           | Drawn -> Protocol.Chat_widget_running { question = q.asked; widget = made.widget; title = made.title }
                           | Undone text -> Protocol.Chat_widget_undone { text })) q.widgets
                      @ List.rev
                          (List.filter_map
                             (fun (at, path) ->
                               match List.exists (function _, Called (Protocol.Action_read { path = acted; _ }) -> acted = path | _ -> false) q.observations with
                               | true -> None
                               | false -> Some (Float.max at (seconds turn.stamp), Protocol.Chat_acted { action = Action_read { path; lines = None } }))
                             q.read))
                    (List.find_opt (fun (q : question) -> q.turn = Some (Chat.Ulid.to_string turn.id)) t.questions))
            @ List.filter_map
                (fun (began, (groom : Protocol.groom)) ->
                  if String.equal groom.after (Chat.Ulid.to_string turn.id) then Some (Float.max began at, Answers turn.id, Protocol.Chat_groomed { groom }) else None)
                t.grooms
        | Answered { text; reply_to; _ }
          when List.exists
                 (fun (_, (groom : Protocol.groom)) ->
                   String.equal groom.turn (Chat.Ulid.to_string reply_to) && match groom.stage with Groom_started { task; _ } -> String.equal (Groom.told task) text | _ -> false)
                 t.grooms ->
            []
        | Answered { text; reply_to; _ } ->
            let doubtful (said : Chat.Conversation.turn) =
              match said.turn with
              | Said { text = asked; _ } when said.id = reply_to -> (
                  match (Sessions.Words.read ~scope:Conversation asked, Sessions.Words.read asked) with
                  | Question _, Follow _ -> Some asked
                  | (Question _ | Setting _ | Addressed _ | Follow _), _ -> None)
              | Said _ | Answered _ | Unanswered _ | Moved _ | Acted _ -> None
            in
            let asked = List.find_opt (fun (said : Chat.Conversation.turn) -> said.id = reply_to) c.turns in
            (at, Answers reply_to, Protocol.Chat_answered { text; worked = Option.map (fun (said : Chat.Conversation.turn) -> Float.max 0. (at -. seconds said.stamp)) asked })
            ::
            (match (List.rev c.turns, c.native) with
            | _, (Continuing _ | Branching _) -> []
            | last :: _, Opening when last.id = turn.id && not (List.exists (fun (g : goal) -> List.exists (fun (item : item) -> item.at >= at) g.items) (owned t c)) ->
                Option.to_list (Option.map (fun asked -> (at, Answers reply_to, Protocol.Chat_offered { text = asked })) (List.find_map doubtful c.turns))
            | _ -> [])
        | Unanswered { fault = Ask_stopped { cause = Budget_spent }; reply_to }
          when List.exists
                 (fun (asked : Chat.Conversation.turn) ->
                   match asked.turn with
                   | Said { text; _ } when asked.id = reply_to ->
                       List.exists
                         (fun (g : goal) -> String.equal g.text text && List.exists (fun (item : item) -> item.at >= seconds asked.stamp) g.items)
                         (owned t c)
                   | Said _ | Answered _ | Unanswered _ | Moved _ | Acted _ -> false)
                 c.turns ->
            []
        | Unanswered { fault; reply_to } -> [ (at, Answers reply_to, Chat_unanswered { fault }) ]
        | Moved { into; kind; by } -> [ (at, During at, Chat_moved_line { into; kind; by }) ]
        | Acted action -> [ (at, During at, Chat_acted { action }) ])
      c.turns
  in
  let gathered entries =
    let rest, steps = List.partition_map (function Protocol.Chat_activity { steps } -> Right steps | entry -> Left entry) entries in
    let cut = Option.value ~default:(List.length rest) (List.find_mapi (fun index -> function Protocol.Chat_made _ | Chat_paused _ -> Some index | _ -> None) rest) in
    match List.concat steps with
    | [] -> rest
    | steps -> List.filteri (fun index _ -> index < cut) rest @ (Protocol.Chat_activity { steps } :: List.filteri (fun index _ -> index >= cut) rest)
  in
  let timed entries = List.map snd (List.stable_sort (fun (one, _) (other, _) -> Float.compare one other) entries) in
  let unrepeated (state : Protocol.chat_state) entries =
    match state with
    | Chat_working { step = Some live; _ } ->
        snd
          (List.fold_right
             (fun entry (seeking, kept) ->
               match (seeking, entry) with
               | `Seeking, Protocol.Chat_activity { steps } -> (
                   ( `Found,
                     match List.rev steps with
                     | [ last ] when last = live -> kept
                     | last :: done_ when last = live -> Protocol.Chat_activity { steps = List.rev done_ } :: kept
                     | _ -> entry :: kept ))
               | (`Seeking | `Found), entry -> (seeking, entry :: kept))
             entries (`Seeking, []))
    | Chat_needs_you _ | Chat_needs_run _ | Chat_needs_capability _ | Chat_needs_consent _ | Chat_working _ | Chat_done | Chat_failed | Chat_idle -> entries
  in
  let counted state entries =
    List.map
      (function
        | Protocol.Chat_activity { steps } ->
            Protocol.Chat_activity { steps = List.map (function text, 1 -> text | text, count -> Printf.sprintf "%s (%d rounds)" text count) (rounds steps) }
        | entry -> entry)
      (unrepeated state entries)
  in
  match (session : Protocol.session_ref) with
  | Thread_session { conversation = id } ->
      Option.map
        (fun c ->
          let { state; _ } = thread_standing t c in
          let pending = List.find_opt (fun (q : question) -> q.conversation = Some id && q.answering = Pending) (List.rev t.questions) in
          let turns =
            List.filter_map
              (fun (turn : Chat.Conversation.turn) ->
                match turn.turn with
                | Said _ ->
                    Some
                      ( turn.id,
                        seconds turn.stamp,
                        List.find_map
                          (fun (later : Chat.Conversation.turn) ->
                            match later.turn with
                            | (Answered { reply_to; _ } | Unanswered { reply_to; _ }) when reply_to = turn.id -> Some (seconds later.stamp)
                            | Said _ | Answered _ | Unanswered _ | Moved _ | Acted _ -> None)
                          c.turns )
                | Answered _ | Unanswered _ | Moved _ | Acted _ -> None)
              c.turns
          in
          let under_way moment =
            let before = List.rev (List.filter (fun (_, stamp, _) -> stamp <= moment) turns) in
            Option.map
              (fun (id, _, _) -> id)
              (List.find_map Fun.id
                 [ List.find_opt (fun (_, _, replied) -> moment <= Option.value ~default:moment replied) before; List.nth_opt before 0; List.nth_opt turns 0 ])
          in
          let owner at = function
            | Opens id -> Some id
            | Answers id ->
                Option.fold
                  ~none:(List.fold_left (fun last (turn, stamp, _) -> if stamp <= at then Some turn else last) (Option.map (fun (turn, _, _) -> turn) (List.nth_opt turns 0)) turns)
                  ~some:(fun _ -> Some id)
                  (List.find_opt (fun (turn, _, _) -> turn = id) turns)
            | During moment -> under_way moment
          in
          let goal_placed (g : goal) =
            let began turn = List.fold_left (fun began (item : item) -> Float.min began item.at) g.touched (List.filter (fun (item : item) -> item.turn = turn) g.items) in
            List.map (fun ((item : item), entry) -> (item.at, During (began item.turn), entry)) (goal_entries g)
          in
          let placed =
            thread_entries c
            @ List.map (fun (at, entry) -> (at, During at, entry)) (Option.fold ~none:[] ~some:(fun (room : Lanes.Room.t) -> room.lines) (Lanes.Room.find t.rooms id) @ failures)
            @ List.filter
                (function _, _, Protocol.Chat_said { text; _ } -> not (List.mem text (said c)) | _, _, _ -> true)
                (List.concat_map goal_placed (owned t c))
          in
          let ordered =
            List.concat_map
              (fun (id, _, _) ->
                let mine = List.filter (fun (at, place, _) -> owner at place = Some id) placed in
                List.filter_map (function _, Opens _, entry -> Some entry | _, (Answers _ | During _), _ -> None) mine
                @ timed
                    (List.filter_map
                       (function
                         | at, Answers _, entry | at, During _, ((Protocol.Chat_acted _ | Chat_moved_line _) as entry) -> Some (at, entry) | _, (Opens _ | During _), _ -> None)
                       mine)
                @ gathered
                    (timed
                       (List.filter_map
                          (function
                            | _, During _, (Protocol.Chat_acted _ | Chat_moved_line _) -> None | at, During _, entry -> Some (at, entry) | _, (Opens _ | Answers _), _ -> None)
                          mine)))
              turns
            @ gathered (timed (List.filter_map (fun (at, place, entry) -> match owner at place with Some _ -> None | None -> Some (at, entry)) placed))
          in
          ({
             session;
             title = c.title;
             state;
             entries = counted state ordered;
             queued;
             consent = Option.bind pending (fun q -> List.nth_opt q.consents 0);
             preview = Option.bind pending (fun q -> q.preview);
             place = None;
             filing = None;
             history = (match (said c, owned t c) with ([] | [ _ ]), ([] | [ _ ]) -> Fresh_chat | _ :: _ :: _, _ | _, _ :: _ :: _ -> Spoken_chat);
             room = Option.map Lanes.Room.shown (Lanes.Room.find t.rooms id);
           }
            : Protocol.chat_thread))
        (List.find_opt (fun c -> conversation c = id) t.threads)
  | Goal_session { goal = id } ->
      Option.map
        (fun (g : goal) ->
          let { state; _ } = goal_part t g in
          ({
             session;
             title = g.text;
             state;
             entries =
               counted state
                 (let entries = goal_entries g in
                  List.concat_map
                    (fun turn -> gathered (timed (List.filter_map (fun ((item : item), entry) -> match item.turn = turn with true -> Some (item.at, entry) | false -> None) entries)))
                    (List.sort_uniq Int.compare (List.map (fun ((item : item), _) -> item.turn) entries))
                  @ timed failures);
             queued;
             consent = None;
             preview = None;
             place = None;
             filing = None;
             history = (match List.filter (fun (item : item) -> match item.said with Words _ -> true | _ -> false) g.items with [] | [ _ ] -> Fresh_chat | _ -> Spoken_chat);
             room = None;
           }
            : Protocol.chat_thread))
        (List.find_opt (fun (g : goal) -> g.id = id) (own t))

type told = Told_words of string | Told_said of Chat.Ulid.t | Told_acted of Protocol.chat_action | Told_answer of string

let told t thread =
  let turns = Option.fold ~none:[] ~some:(fun (c : Chat.Conversation.t) -> List.rev c.turns) (List.find_opt (fun c -> conversation c = thread) t.threads) in
  List.concat_map
    (fun (g : goal) ->
      match (g.owner = Some thread, g.course) with
      | true, Ended _ ->
          List.filter_map
            (fun (item : item) ->
              match item.said with
              | Words { text; _ } ->
                  Some
                    (Option.fold ~none:(Told_words text)
                       ~some:(fun said -> Told_said said)
                       (List.find_map
                          (fun (turn : Chat.Conversation.turn) ->
                            match turn.turn with
                            | Said { text = spoken; _ } when spoken = text -> Some turn.id
                            | Said _ | Answered _ | Unanswered _ | Moved _ | Acted _ -> None)
                          turns))
              | Acted action -> Some (Told_acted action)
              | Workspaces { direct = Some folder; _ } -> Some (Told_acted (Action_opened { folder }))
              | Message { text; _ } | Summary text | Asked { question = text; _ } -> Some (Told_answer text)
              | Step _ | Failure _ | Paused _ | Workspaces { direct = None; _ } | Edited _ | Made _ -> None)
            (List.stable_sort (fun (one : item) (other : item) -> Float.compare one.at other.at) (List.rev g.items))
      | true, Going | false, (Going | Ended _) -> [])
    t.goals

let opened t goal =
  Option.bind (List.find_opt (fun (g : goal) -> g.id = goal) t.goals) (fun (g : goal) ->
      Option.bind g.owner (fun owner ->
          match (List.find_opt (fun c -> conversation c = owner) t.threads, List.filter (fun (other : goal) -> other.owner = Some owner) t.goals, g.course) with
          | Some c, [ _ ], Ended _ when List.length (said c) <= 1 ->
              Option.map (fun folder -> (owner, folder)) (List.find_map (fun (item : item) -> match item.said with Workspaces { direct; _ } -> direct | _ -> None) g.items)
          | (Some _ | None), _, (Going | Ended _) -> None))
