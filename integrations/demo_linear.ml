open Jsonkit.Primitives

type person = { id : string; name : string } [@@deriving to_json, jsonschema]
type comment = { id : string; body : string; created_at : string [@key "createdAt"]; author : person } [@@deriving to_json, jsonschema]
type comments = { comments : comment list } [@@deriving to_json, jsonschema]
type priority = { value : int; name : string } [@@deriving to_json, jsonschema]

type issue = {
  id : string;
  identifier : string;
  title : string;
  description : string;
  url : string;
  priority : priority;
  status : string;
  status_type : string; [@key "statusType"]
  labels : string list;
  team : string;
  team_id : string; [@key "teamId"]
  created_at : string; [@key "createdAt"]
  updated_at : string; [@key "updatedAt"]
  assignee : string option; [@option] [@drop_default]
  assignee_id : string option; [@key "assigneeId"] [@option] [@drop_default]
  project : string option; [@option] [@drop_default]
  cycle : string option; [@option] [@drop_default]
  cycle_id : string option; [@key "cycleId"] [@option] [@drop_default]
  cycle_number : int option; [@key "cycleNumber"] [@option] [@drop_default]
}
[@@deriving to_json, jsonschema]

type team = { id : string; key : string; name : string } [@@deriving to_json, jsonschema]
type teams = { teams : team list } [@@deriving to_json, jsonschema]
type user = { id : string; name : string; display_name : string [@key "displayName"]; is_me : bool [@key "isMe"] } [@@deriving to_json, jsonschema]
type users = { users : user list } [@@deriving to_json, jsonschema]
type status = { id : string; name : string; kind : string [@key "type"] } [@@deriving to_json, jsonschema]
type statuses = { statuses : status list } [@@deriving to_json, jsonschema]

type cycle = {
  id : string;
  number : int;
  name : string;
  starts_at : string; [@key "startsAt"]
  ends_at : string; [@key "endsAt"]
  is_active : bool; [@key "isActive"]
  issue_count : int; [@key "issueCount"]
  completed_issue_count : int; [@key "completedIssueCount"]
}
[@@deriving to_json, jsonschema]

type cycles = { cycles : cycle list } [@@deriving to_json, jsonschema]
type project = { id : string; name : string; summary : string; state : string; target_date : string [@key "targetDate"]; lead : person } [@@deriving to_json, jsonschema]
type projects = { projects : project list } [@@deriving to_json, jsonschema]
type issues = { issues : issue list; has_next_page : bool [@key "hasNextPage"] } [@@deriving to_json, jsonschema]

type team_query = { query : string option [@option] [@description "Part of a team name"] } [@@deriving of_json, jsonschema]
type user_query = { query : string option [@option] [@description "Part of a name"] } [@@deriving of_json, jsonschema]
type by_team = { team : string [@description "Team name, key or id"] } [@@deriving of_json, jsonschema]

type cycle_phase = Current [@name "current"] | Previous [@name "previous"] | Next [@name "next"]
[@@deriving of_json, jsonschema] [@@compact_variants]

type cycle_query = { team_id : string [@key "teamId"] [@description "Team id"]; kind : cycle_phase option [@key "type"] [@option] [@description "Which cycle"] }
[@@deriving of_json, jsonschema]

type project_query = {
  team : string option; [@option] [@description "Team name, key or id"]
  limit : int option; [@option] [@description "How many to return, 50 by default"]
}
[@@deriving of_json, jsonschema]

type issue_query = {
  query : string option; [@option] [@description "Text in the title or description"]
  team : string option; [@option] [@description "Team name, key or id"]
  state : string option; [@option] [@description "Status name, type or id"]
  assignee : string option; [@option] [@description "A person's name or id, or \"me\""]
  project : string option; [@option] [@description "Project name or id"]
  cycle : string option; [@option] [@description "Cycle name, number or id"]
  label : string option; [@option] [@description "Label name"]
  limit : int option; [@option] [@description "How many to return, 50 by default"]
}
[@@deriving of_json, jsonschema]

type by_issue = { id : string [@description "Identifier, like UI-15"] } [@@deriving of_json, jsonschema]
type comment_query = { issue_id : string [@key "issueId"] [@description "Issue identifier"] } [@@deriving of_json, jsonschema]
type comment_save = { issue_id : string [@key "issueId"] [@description "Issue identifier"]; body : string [@description "Markdown"] } [@@deriving of_json, jsonschema]

module Edit = struct
  type t = Unchanged | Clear | Named of string

  let of_json = function
    | `Null -> Clear
    | `String value -> Named value
    | json -> Jsonkit.of_json_error ~json "expected a name or null"

  let to_json = function Named value -> `String value | Clear | Unchanged -> `Null
  let t_jsonschema = Derived.alternatives [ string_jsonschema; unit_jsonschema ]
end

type issue_save = {
  id : string option; [@option] [@description "Identifier of the issue to update; leave out to create"]
  title : string option; [@option] [@description "Title"]
  team : string option; [@option] [@description "Team name, key or id; needed to create"]
  description : string option; [@option] [@description "Markdown"]
  state : Edit.t; [@default Edit.Unchanged] [@description "Status name or id"]
  assignee : Edit.t; [@default Edit.Unchanged] [@description "A person's name or id, \"me\", or null"]
  priority : int option; [@option] [@description "0 none, 1 urgent, 2 high, 3 medium, 4 low"]
  project : Edit.t; [@default Edit.Unchanged] [@description "Project name or id"]
  cycle : Edit.t; [@default Edit.Unchanged] [@description "Cycle name, number or id"]
  labels : string list option; [@option] [@description "Label names"]
}
[@@deriving of_json, jsonschema]

let linear (world : World.Linear.t) =
  let issues = ref world.issues in
  let team_key, team_name = world.team in
  let ( let* ) = Result.bind in
  let same a b = String.lowercase_ascii a = String.lowercase_ascii b in
  let now () =
    let at = Unix.gmtime (Unix.time ()) in
    Printf.sprintf "%04d-%02d-%02dT%02d:%02d:%02d.000Z" (at.tm_year + 1900) (at.tm_mon + 1) at.tm_mday at.tm_hour at.tm_min at.tm_sec
  in
  let user_id name = "user-" ^ String.lowercase_ascii name in
  let status_id (status : World.Linear.status) = "status-" ^ String.concat "-" (String.split_on_char ' ' (String.lowercase_ascii status.name)) in
  let kind_name = function
    | World.Linear.Backlog -> "backlog"
    | Unstarted -> "unstarted"
    | Started -> "started"
    | Completed -> "completed"
    | Canceled -> "canceled"
  in
  let status_of name = List.find_opt (fun (status : World.Linear.status) -> same status.name name) world.statuses in
  let cycle_of number = List.find_opt (fun (cycle : World.Linear.cycle) -> cycle.number = number) world.cycles in
  let cycle_id (cycle : World.Linear.cycle) = Printf.sprintf "cycle-%d" cycle.number in
  let project_id (project : World.Linear.project) = "project-" ^ String.concat "-" (String.split_on_char ' ' (String.lowercase_ascii project.name)) in
  let priority_name priority = Option.value ~default:"No priority" (List.assoc_opt priority [ (1, "Urgent"); (2, "High"); (3, "Medium"); (4, "Low") ]) in
  let author name : person = { id = user_id name; name } in
  let comment_json (issue : World.Linear.issue) index (comment : World.Linear.comment) =
    { id = Printf.sprintf "%s-comment-%d" issue.id (index + 1); body = comment.body; created_at = comment.created; author = author comment.author }
  in
  let issue_json (issue : World.Linear.issue) =
    let status = status_of issue.status in
    let cycle = Option.bind issue.cycle cycle_of in
    {
      id = issue.id; identifier = issue.id; title = issue.title; description = issue.description;
      url = Printf.sprintf "https://linear.app/%s/issue/%s" (String.lowercase_ascii team_key) issue.id;
      priority = { value = issue.priority; name = priority_name issue.priority };
      status = issue.status; status_type = Option.fold ~none:"unstarted" ~some:(fun (status : World.Linear.status) -> kind_name status.kind) status;
      labels = issue.labels; team = team_name; team_id = team_key; created_at = issue.created; updated_at = issue.updated;
      assignee = issue.assignee; assignee_id = Option.map user_id issue.assignee; project = issue.project;
      cycle = Option.map (fun (cycle : World.Linear.cycle) -> cycle.name) cycle;
      cycle_id = Option.map cycle_id cycle; cycle_number = Option.map (fun (cycle : World.Linear.cycle) -> cycle.number) cycle;
    }
  in
  let found wanted =
    Option.to_result ~none:(Tool.unknown "issue" (`String wanted)) (List.find_opt (fun (issue : World.Linear.issue) -> same issue.id wanted) !issues)
  in
  let person wanted =
    if same wanted "me" then Ok world.me
    else Option.to_result ~none:(Tool.unknown "user" (`String wanted)) (List.find_opt (fun name -> same name wanted || user_id name = wanted) world.people)
  in
  let cycle_named wanted =
    Option.to_result ~none:(Tool.unknown "cycle" (`String wanted))
      (List.find_opt
         (fun (cycle : World.Linear.cycle) -> same cycle.name wanted || cycle_id cycle = wanted || string_of_int cycle.number = wanted)
         world.cycles)
  in
  let project_named wanted =
    Option.to_result ~none:(Tool.unknown "project" (`String wanted))
      (List.find_opt (fun (project : World.Linear.project) -> same project.name wanted || project_id project = wanted) world.projects)
  in
  let status_named wanted =
    Option.to_result ~none:(Tool.unknown "status" (`String wanted))
      (List.find_opt (fun (status : World.Linear.status) -> same status.name wanted || status_id status = wanted) world.statuses)
  in
  let team_given wanted =
    Option.fold ~none:(Ok ())
      ~some:(fun wanted -> if same wanted team_key || same wanted team_name then Ok () else Error (Tool.unknown "team" (`String wanted)))
      wanted
  in
  let set edit resolve change issue =
    let* issue = issue in
    match edit with
    | Edit.Unchanged -> Ok issue
    | Clear -> Ok (change issue None)
    | Named wanted -> Result.map (fun value -> change issue (Some value)) (resolve wanted)
  in
  let saved (arguments : issue_save) (issue : World.Linear.issue) =
    let* issue =
      Ok issue
      |> set arguments.assignee person (fun (issue : World.Linear.issue) assignee -> { issue with assignee })
      |> set arguments.cycle cycle_named (fun (issue : World.Linear.issue) cycle -> { issue with cycle = Option.map (fun (cycle : World.Linear.cycle) -> cycle.number) cycle })
      |> set arguments.project project_named (fun (issue : World.Linear.issue) project ->
             { issue with project = Option.map (fun (project : World.Linear.project) -> project.name) project })
      |> set arguments.state status_named (fun (issue : World.Linear.issue) status ->
             Option.fold ~none:issue ~some:(fun (status : World.Linear.status) -> { issue with status = status.name }) status)
    in
    Ok
      {
        issue with
        title = Option.value ~default:issue.title arguments.title;
        description = Option.value ~default:issue.description arguments.description;
        priority = Option.value ~default:issue.priority arguments.priority;
        labels = Option.value ~default:issue.labels arguments.labels;
        updated = now ();
      }
  in
  [
    Tool.typed ~name:"list_teams" ~about:"Teams in the Linear workspace." ~answer:teams_jsonschema Tool.Reads
      { schema = team_query_jsonschema; of_json = team_query_of_json } teams_to_json
      (fun _ -> Ok { teams = [ { id = team_key; key = team_key; name = team_name } ] });
    Tool.typed ~name:"list_users" ~about:"People in the workspace." ~answer:users_jsonschema Tool.Reads
      { schema = user_query_jsonschema; of_json = user_query_of_json } users_to_json
      (fun _ -> Ok { users = List.map (fun name -> { id = user_id name; name; display_name = name; is_me = name = world.me }) world.people });
    Tool.typed ~name:"list_issue_statuses"
      ~about:"A team's workflow statuses, in board order, each with its type: backlog, unstarted, started, completed or canceled."
      ~answer:statuses_jsonschema Tool.Reads { schema = by_team_jsonschema; of_json = by_team_of_json } statuses_to_json
      (fun ({ team } : by_team) ->
        let* () = team_given (Some team) in
        let statuses = List.map (fun (status : World.Linear.status) -> { id = status_id status; name = status.name; kind = kind_name status.kind }) world.statuses in
        Ok { statuses });
    Tool.typed ~name:"list_cycles" ~about:"A team's cycles; type picks the current, previous or next one." ~answer:cycles_jsonschema Tool.Reads
      { schema = cycle_query_jsonschema; of_json = cycle_query_of_json } cycles_to_json
      (fun ({ team_id; kind } : cycle_query) ->
        let* () = team_given (Some team_id) in
        let phase = function World.Linear.Previous -> Previous | Current -> Current | Next -> Next in
        let cycles =
          List.filter_map
            (fun (cycle : World.Linear.cycle) ->
              if Option.fold ~none:true ~some:(( = ) (phase cycle.phase)) kind then
                let inside = List.filter (fun (issue : World.Linear.issue) -> issue.cycle = Some cycle.number) !issues in
                let finished =
                  List.filter
                    (fun (issue : World.Linear.issue) ->
                      Option.fold ~none:false ~some:(fun (status : World.Linear.status) -> status.kind = World.Linear.Completed) (status_of issue.status))
                    inside
                in
                Some {
                  id = cycle_id cycle; number = cycle.number; name = cycle.name;
                  starts_at = cycle.starts ^ "T00:00:00.000Z"; ends_at = cycle.ends ^ "T00:00:00.000Z";
                  is_active = cycle.phase = World.Linear.Current; issue_count = List.length inside; completed_issue_count = List.length finished;
                }
              else None)
            world.cycles
        in
        Ok { cycles });
    Tool.typed ~name:"list_projects" ~about:"Projects with their lead, state and target date." ~answer:projects_jsonschema Tool.Reads
      { schema = project_query_jsonschema; of_json = project_query_of_json } projects_to_json
      (fun ({ team; _ } : project_query) ->
        let* () = team_given team in
        let projects =
          List.map
            (fun (project : World.Linear.project) ->
              { id = project_id project; name = project.name; summary = project.summary; state = project.state; target_date = project.target; lead = author project.lead })
            world.projects
        in
        Ok { projects });
    Tool.typed ~name:"list_issues" ~about:"Issues, newest change first; filter by team, state, assignee (\"me\" is you), project, cycle, label or a text query."
      ~answer:issues_jsonschema Tool.Reads { schema = issue_query_jsonschema; of_json = issue_query_of_json } issues_to_json
      (fun (arguments : issue_query) ->
        let* () = team_given arguments.team in
        let filter wanted resolve keeps =
          Option.fold ~none:(Ok (fun _ -> true)) ~some:(fun wanted -> Result.map keeps (resolve wanted)) wanted
        in
        let* assigned = filter arguments.assignee person (fun name (issue : World.Linear.issue) -> issue.assignee = Some name) in
        let* cycled = filter arguments.cycle cycle_named (fun (cycle : World.Linear.cycle) (issue : World.Linear.issue) -> issue.cycle = Some cycle.number) in
        let* projected = filter arguments.project project_named (fun (project : World.Linear.project) (issue : World.Linear.issue) -> issue.project = Some project.name) in
        let stated =
          Option.fold
            ~none:(fun _ -> true)
            ~some:(fun wanted (issue : World.Linear.issue) ->
              same issue.status wanted
              || Option.fold ~none:false
                   ~some:(fun (status : World.Linear.status) -> status_id status = wanted || kind_name status.kind = String.lowercase_ascii wanted)
                   (status_of issue.status))
            arguments.state
        in
        let labelled =
          Option.fold ~none:(fun _ -> true) ~some:(fun wanted (issue : World.Linear.issue) -> List.exists (same wanted) issue.labels) arguments.label
        in
        let query = Option.value ~default:"" arguments.query in
        let matching =
          List.filter
            (fun (issue : World.Linear.issue) ->
              assigned issue && cycled issue && projected issue && stated issue && labelled issue
              && Demo_work.contains query [ issue.id; issue.title; issue.description ])
            !issues
        in
        let sorted = List.stable_sort (fun (a : World.Linear.issue) (b : World.Linear.issue) -> compare b.updated a.updated) matching in
        let size = Option.value ~default:50 arguments.limit in
        Ok { issues = List.map issue_json (List.filteri (fun i _ -> i < size) sorted); has_next_page = List.length sorted > size });
    Tool.typed ~name:"get_issue" ~about:"One issue by its identifier, with its description." ~answer:issue_jsonschema Tool.Reads
      { schema = by_issue_jsonschema; of_json = by_issue_of_json } issue_to_json
      (fun ({ id } : by_issue) -> Result.map issue_json (found id));
    Tool.typed ~name:"save_issue"
      ~about:"Create an issue (title and team, no id) or update one by id: title, description, state, assignee (null unassigns), priority 0-4, project, cycle, labels."
      ~answer:issue_jsonschema Tool.Changes { schema = issue_save_jsonschema; of_json = issue_save_of_json } issue_to_json
      (fun (arguments : issue_save) ->
        match arguments.id with
        | Some id ->
            let* issue = found id in
            let* changed = saved arguments issue in
            issues := List.map (fun (other : World.Linear.issue) -> if other.id = changed.id then changed else other) !issues;
            Ok (issue_json changed)
        | None ->
            let required key = Option.to_result ~none:{ Tool.code = "missing_argument"; id = `String key; text = "Missing argument " ^ key } in
            let* title = required "title" arguments.title in
            let* team = required "team" arguments.team in
            let* () = team_given (Some team) in
            let number (issue : World.Linear.issue) =
              Option.value ~default:0 (Option.bind (List.nth_opt (String.split_on_char '-' issue.id) 1) int_of_string_opt)
            in
            let status =
              Option.fold ~none:"Backlog" ~some:(fun (status : World.Linear.status) -> status.name)
                (List.find_opt (fun (status : World.Linear.status) -> status.kind = World.Linear.Unstarted) world.statuses)
            in
            let* created =
              saved arguments
                {
                  World.Linear.id = Printf.sprintf "%s-%d" team_key (1 + List.fold_left (fun most issue -> max most (number issue)) 0 !issues);
                  title; status; assignee = None; priority = 0; project = None; cycle = None;
                  labels = []; created = now (); updated = now (); description = ""; comments = [];
                }
            in
            issues := !issues @ [ created ];
            Ok (issue_json created));
    Tool.typed ~name:"list_comments" ~about:"The comments on an issue, oldest first." ~answer:comments_jsonschema Tool.Reads
      { schema = comment_query_jsonschema; of_json = comment_query_of_json } comments_to_json
      (fun ({ issue_id } : comment_query) ->
        Result.map (fun (issue : World.Linear.issue) -> { comments = List.mapi (comment_json issue) issue.comments }) (found issue_id));
    Tool.typed ~name:"save_comment" ~about:"Comment on an issue." ~answer:comment_jsonschema Tool.Changes
      { schema = comment_save_jsonschema; of_json = comment_save_of_json } comment_to_json
      (fun ({ issue_id; body } : comment_save) ->
        let* issue = found issue_id in
        let comment = { World.Linear.author = world.me; created = now (); body } in
        let changed = { issue with comments = issue.comments @ [ comment ]; updated = now () } in
        issues := List.map (fun (other : World.Linear.issue) -> if other.id = changed.id then changed else other) !issues;
        Ok (comment_json changed (List.length issue.comments) comment));
  ]

let servers (world : World.t) = [ ("linear", fun () -> linear world.linear) ]
