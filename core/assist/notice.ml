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
              | Agent_failed { agent; reason } -> Some (Broke { agent; fault = `Reason reason })
              | Agent_faulted { agent; fault } -> Some (Broke { agent; fault = `Fault fault })
              | Goal_ended { goal; ending } -> Some (Ended { goal; ending })
              | Question_answered { question; _ } -> Option.map (fun text -> Answered { question; text }) (List.assoc_opt question asked)
              | _ -> None))
          events))

let json events notices =
  let goals = Hashtbl.create 16 and agents = Hashtbl.create 32 in
  List.iter
    (fun (event : Protocol.event) ->
      match event.body with
      | Goal_created { goal; text } -> Hashtbl.replace goals goal text
      | Agent_spawned { agent; goal; task; _ } -> Hashtbl.replace agents agent (goal, task)
      | _ -> ())
    events;
  let notice { seq; time; about } =
    let goal_json (Protocol.Goal_id id as goal) = `Assoc [ ("id", `String id); ("text", Option.fold ~none:`Null ~some:(fun text -> `String text) (Hashtbl.find_opt goals goal)) ] in
    let agent_json (Protocol.Agent_id id as agent) =
      `Assoc [ ("id", `String id); ("task", Option.fold ~none:`Null ~some:(fun (_, task) -> `String task) (Hashtbl.find_opt agents agent)) ]
    in
    let owner agent = Option.fold ~none:`Null ~some:(fun (goal, _) -> goal_json goal) (Hashtbl.find_opt agents agent) in
    let target kind id = `Assoc [ ("kind", `String kind); ("id", `String id) ] in
    let stamp =
      let t = Unix.gmtime time in
      Printf.sprintf "%04d-%02d-%02dT%02d:%02d:%02dZ" (t.tm_year + 1900) (t.tm_mon + 1) t.tm_mday t.tm_hour t.tm_min t.tm_sec
    in
    let target, agent, goal, detail =
      match about with
      | Asked { decision = Decision_id id; agent; question } -> (target "decision" id, agent_json agent, owner agent, `String question)
      | Consent { consent = Consent_id id; asker; call; _ } ->
          ( target "consent" id,
            (match asker with For_agent agent -> agent_json agent | For_widget _ | For_review _ | For_teaide -> `Null),
            (match asker with For_agent agent -> owner agent | For_widget _ | For_review _ | For_teaide -> `Null),
            match call with
            | Integration_call { integration; tool; _ } -> `Assoc [ ("integration", `String integration); ("tool", `String tool) ]
            | Command_call { title; _ } -> `String ("Run " ^ title)
            | Teagent_question { question } -> `String question
            | App_rights { title; _ } -> `String ("Rights for " ^ title)
            | Toolchain_switch { switch; _ } -> `String ("Use opam switch " ^ switch)
            | App_install { title; step = Fresh_install; _ } -> `String ("Install " ^ title)
            | App_install { title; step = Grown_rights _; _ } -> `String ("Update " ^ title) )
      | Staged { diff = Diff_id id; agent; claim } -> (target "diff" id, agent_json agent, owner agent, `String claim)
      | Clashed { diff = Diff_id id; goal; files } -> (target "conflict" id, `Null, goal_json goal, `List (List.map (fun file -> `String file) files))
      | Finished { agent = Agent_id id as agent; summary } -> (target "agent" id, agent_json agent, owner agent, `String summary)
      | Broke { agent = Agent_id id as agent; fault } ->
          ( target "agent" id,
            agent_json agent,
            owner agent,
            match fault with `Reason reason -> `String reason | `Fault fault -> Protocol.agent_fault_to_json fault )
      | Ended { goal = Goal_id id as goal; ending } -> (target "goal" id, `Null, goal_json goal, Protocol.goal_ending_to_json ending)
      | Answered { question = Question_id id; text } -> (target "question" id, `Null, `Null, `String text)
    in
    `Assoc
      [
        ("seq", `Int seq);
        ("time", `String stamp);
        ("kind", Yojson.Safe.Util.member "tag" (Protocol.notice_kind_to_json (kind about)));
        ("target", target);
        ("agent", agent);
        ("goal", goal);
        ("detail", detail);
        ("said", match about with Consent { said = Some said; _ } -> `String said | Consent { said = None; _ } | Asked _ | Staged _ | Clashed _ | Finished _ | Broke _ | Ended _ | Answered _ -> `Null);
      ]
  in
  `List (List.map notice notices)
