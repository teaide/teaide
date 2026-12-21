open Jsonkit.Primitives

type about =
  | Asked of { decision : Protocol.decision_id; agent : Protocol.agent_id; question : string }
  | Consent of { consent : Protocol.consent_id; asker : Protocol.asker; call : Protocol.consent_call; said : string option }
  | Staged of { diff : Protocol.diff_id; agent : Protocol.agent_id; claim : string }
  | Clashed of { diff : Protocol.diff_id; goal : Protocol.goal_id; files : string list }
  | Finished of { agent : Protocol.agent_id; summary : string }
  | Broke of { agent : Protocol.agent_id; fault : [ `Reason of string | `Fault of Protocol.agent_fault ] }
  | Ended of { goal : Protocol.goal_id; ending : Protocol.goal_ending }
  | Answered of { question : Protocol.question_id; text : string }

type t = { seq : int; time : float; about : about }

let kind : about -> Protocol.notice_kind = function
  | Asked _ -> About_question
  | Consent _ -> About_consent
  | Staged _ -> About_diff
  | Clashed _ -> About_conflict
  | Finished _ -> About_finish
  | Broke _ -> About_failure
  | Ended _ -> About_goal_end
  | Answered _ -> About_answer

let kinds : Protocol.notice_kind list =
  [ About_question; About_consent; About_diff; About_conflict; About_finish; About_failure; About_goal_end; About_answer ]

let feed events =
  let asked = List.filter_map (fun (event : Protocol.event) -> match event.body with Question_asked { question; text; _ } -> Some (question, text) | _ -> None) events in
  let written = List.filter_map (fun (event : Protocol.event) -> match event.body with Diff_applied { diff; _ } -> Some diff | _ -> None) events in
  let planners =
    List.filter_map (fun (event : Protocol.event) -> match event.body with Agent_spawned { agent; parent = None; _ } -> Some agent | _ -> None) events
  in
  List.filteri
    (fun index _ -> index < 100)
    (List.rev
       (List.filter_map
          (fun (event : Protocol.event) ->
            Option.map
              (fun about -> { seq = event.seq; time = event.ts; about })
              (match event.body with
              | Decision_asked { decision; agent; question; _ } -> Some (Asked { decision; agent; question })
              | Consent_asked { consent; asker; call; said; _ } -> Some (Consent { consent; asker; call; said })
              | Diff_staged { diff; author = By_agent agent; claim; _ } when not (List.mem diff written) -> Some (Staged { diff; agent; claim })
              | Merge_conflicted { diff; goal; files } -> Some (Clashed { diff; goal; files })
              | Agent_finished { agent; summary } when not (List.mem agent planners) -> Some (Finished { agent; summary })
              | Agent_failed { agent; reason; _ } -> Some (Broke { agent; fault = `Reason reason })
              | Agent_faulted { agent; fault } -> Some (Broke { agent; fault = `Fault fault })
              | Goal_ended { goal; ending } -> Some (Ended { goal; ending })
              | Question_answered { question; _ } -> Option.map (fun text -> Answered { question; text }) (List.assoc_opt question asked)
              | _ -> None))
          events))

module Shown = struct
  type target_kind =
    | To_decision [@name "decision"]
    | To_consent [@name "consent"]
    | To_diff [@name "diff"]
    | To_conflict [@name "conflict"]
    | To_agent [@name "agent"]
    | To_goal [@name "goal"]
    | To_question [@name "question"]
  [@@deriving to_json] [@@compact_variants]

  type target = { kind : target_kind; id : string } [@@deriving to_json]
  type agent = { id : Protocol.agent_id; task : string option } [@@deriving to_json]
  type goal = { id : Protocol.goal_id; text : string option } [@@deriving to_json]

  type detail =
    | Said of string [@name "said"]
    | Called of { integration : string; tool : string } [@name "called"]
    | In_files of string list [@name "files"]
    | Goal_ending of Protocol.goal_ending [@name "ended"]
    | Faulted of Protocol.agent_fault [@name "faulted"]
  [@@deriving to_json] [@@compact_variants]

  type t = {
    seq : int;
    time : string;
    kind : Protocol.notice_kind;
    target : target;
    agent : agent option;
    goal : goal option;
    detail : detail;
    said : string option;
  }
  [@@deriving to_json]
end

let shown events notices =
  let goals = Hashtbl.create 16 and agents = Hashtbl.create 32 in
  List.iter
    (fun (event : Protocol.event) ->
      match event.body with
      | Goal_created { goal; text } -> Hashtbl.replace goals goal text
      | Agent_spawned { agent; goal; task; _ } -> Hashtbl.replace agents agent (goal, task)
      | _ -> ())
    events;
  let notice { seq; time; about } : Shown.t =
    let goal_shown id = Some { Shown.id; text = Hashtbl.find_opt goals id } in
    let agent_shown id = Some { Shown.id; task = Option.map snd (Hashtbl.find_opt agents id) } in
    let owner agent = Option.bind (Hashtbl.find_opt agents agent) (fun (goal, _) -> goal_shown goal) in
    let time =
      let t = Unix.gmtime time in
      Printf.sprintf "%04d-%02d-%02dT%02d:%02d:%02dZ" (t.tm_year + 1900) (t.tm_mon + 1) t.tm_mday t.tm_hour t.tm_min t.tm_sec
    in
    let shown on id ?agent ?goal ?said detail =
      let owned = Option.fold ~none:(Option.bind agent owner) ~some:goal_shown goal in
      { Shown.seq; time; kind = kind about; target = { kind = on; id }; agent = Option.bind agent agent_shown; goal = owned; detail; said }
    in
    match about with
    | Asked { decision = Decision_id id; agent; question } -> shown To_decision id ~agent (Said question)
    | Consent { consent = Consent_id id; asker; call; said } ->
        shown To_consent id ?said
          ?agent:(match asker with For_agent agent -> Some agent | For_widget _ | For_review _ | For_teaide -> None)
          (match call with
          | Integration_call { integration; tool; _ } -> Called { integration; tool }
          | Command_call { title; _ } -> Said ("Run " ^ title)
          | Command_proposal { title; _ } -> Said ("Add the command " ^ title)
          | Teagent_question { question } -> Said question
          | App_rights { title; _ } -> Said ("Rights for " ^ title)
          | Toolchain_switch { switch; _ } -> Said ("Use opam switch " ^ switch)
          | Microphone_call _ -> Said "Use your microphone"
          | App_install { title; step = Fresh_install; _ } -> Said ("Install " ^ title)
          | App_install { title; step = Grown_rights _; _ } -> Said ("Update " ^ title))
    | Staged { diff = Diff_id id; agent; claim } -> shown To_diff id ~agent (Said claim)
    | Clashed { diff = Diff_id id; goal; files } -> shown To_conflict id ~goal (In_files files)
    | Finished { agent = Agent_id id as agent; summary } -> shown To_agent id ~agent (Said summary)
    | Broke { agent = Agent_id id as agent; fault } ->
        shown To_agent id ~agent (match fault with `Reason reason -> Said reason | `Fault fault -> Faulted fault)
    | Ended { goal = Goal_id id as goal; ending } -> shown To_goal id ~goal (Goal_ending ending)
    | Answered { question = Question_id id; text } -> shown To_question id (Said text)
  in
  List.map notice notices
