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
  let comment_json (issue : World.Linear.issue) index (comment : World.Linear.comment) =
    `Assoc
      [
        ("id", `String (Printf.sprintf "%s-comment-%d" issue.id (index + 1)));
        ("body", `String comment.body);
        ("createdAt", `String comment.created);
        ("author", `Assoc [ ("id", `String (user_id comment.author)); ("name", `String comment.author) ]);
      ]
  in
  let issue_json (issue : World.Linear.issue) =
    let status = status_of issue.status in
    let cycle = Option.bind issue.cycle cycle_of in
    `Assoc
      ([
         ("id", `String issue.id);
         ("identifier", `String issue.id);
         ("title", `String issue.title);
         ("description", `String issue.description);
         ("url", `String (Printf.sprintf "https://linear.app/%s/issue/%s" (String.lowercase_ascii team_key) issue.id));
         ("priority", `Assoc [ ("value", `Int issue.priority); ("name", `String (priority_name issue.priority)) ]);
         ("status", `String issue.status);
         ("statusType", `String (Option.fold ~none:"unstarted" ~some:(fun (status : World.Linear.status) -> kind_name status.kind) status));
         ("labels", `List (List.map (fun label -> `String label) issue.labels));
         ("team", `String team_name);
         ("teamId", `String team_key);
         ("createdAt", `String issue.created);
         ("updatedAt", `String issue.updated);
       ]
      @ Option.fold ~none:[] ~some:(fun name -> [ ("assignee", `String name); ("assigneeId", `String (user_id name)) ]) issue.assignee
      @ Option.fold ~none:[] ~some:(fun name -> [ ("project", `String name) ]) issue.project
      @ Option.fold ~none:[]
          ~some:(fun (cycle : World.Linear.cycle) -> [ ("cycle", `String cycle.name); ("cycleId", `String (cycle_id cycle)); ("cycleNumber", `Int cycle.number) ])
          cycle)
  in
  let found key arguments =
    let* wanted = By_fields.given arguments key in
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
  let team_given arguments =
    Option.fold ~none:(Ok ())
      ~some:(fun wanted -> if same wanted team_key || same wanted team_name then Ok () else Error (Tool.unknown "team" (`String wanted)))
      (By_fields.text arguments "team")
  in
  let set arguments key resolve change (issue : (World.Linear.issue, Tool.failure) result) =
    let* issue = issue in
    match Yojson.Safe.Util.member key arguments with
    | `Null when List.mem_assoc key (match arguments with `Assoc fields -> fields | _ -> []) -> Ok (change issue None)
    | `String wanted -> Result.map (fun value -> change issue (Some value)) (resolve wanted)
    | _ -> Ok issue
  in
  let saved arguments (issue : World.Linear.issue) =
    let* issue =
      Ok issue
      |> set arguments "assignee" person (fun issue assignee -> { issue with assignee })
      |> set arguments "cycle" cycle_named (fun issue cycle -> { issue with cycle = Option.map (fun (cycle : World.Linear.cycle) -> cycle.number) cycle })
      |> set arguments "project" project_named (fun issue project ->
             { issue with project = Option.map (fun (project : World.Linear.project) -> project.name) project })
      |> set arguments "state" status_named (fun issue status ->
             Option.fold ~none:issue ~some:(fun (status : World.Linear.status) -> { issue with status = status.name }) status)
    in
    let labels =
      match Yojson.Safe.Util.member "labels" arguments with
      | `List labels -> List.filter_map Yojson.Safe.Util.to_string_option labels
      | _ -> issue.labels
    in
    Ok
      {
        issue with
        title = Option.value ~default:issue.title (By_fields.text arguments "title");
        description = Option.value ~default:issue.description (By_fields.text arguments "description");
        priority = By_fields.number arguments "priority" ~default:issue.priority;
        labels;
        updated = now ();
      }
  in
  let limit = By_fields.optional "limit" `Integer "How many to return, 50 by default" in
  [
    {
      By_fields.name = "list_teams";
      about = "Teams in the Linear workspace.";
      access = Tool.Reads;
      fields = [ By_fields.optional "query" `String "Part of a team name" ];
      run = (fun _ -> Ok (`Assoc [ ("teams", `List [ `Assoc [ ("id", `String team_key); ("key", `String team_key); ("name", `String team_name) ] ]) ]));
    };
    {
      name = "list_users";
      about = "People in the workspace.";
      access = Tool.Reads;
      fields = [ By_fields.optional "query" `String "Part of a name" ];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ( "users",
                   `List
                     (List.map
                        (fun name ->
                          `Assoc
                            [
                              ("id", `String (user_id name));
                              ("name", `String name);
                              ("displayName", `String name);
                              ("isMe", `Bool (name = world.me));
                            ])
                        world.people) );
               ]));
    };
    {
      name = "list_issue_statuses";
      about = "A team's workflow statuses, in board order, each with its type: backlog, unstarted, started, completed or canceled.";
      access = Tool.Reads;
      fields = [ By_fields.required "team" `String "Team name, key or id" ];
      run =
        (fun arguments ->
          let* () = team_given arguments in
          Ok
            (`Assoc
               [
                 ( "statuses",
                   `List
                     (List.map
                        (fun (status : World.Linear.status) ->
                          `Assoc [ ("id", `String (status_id status)); ("name", `String status.name); ("type", `String (kind_name status.kind)) ])
                        world.statuses) );
               ]));
    };
    {
      name = "list_cycles";
      about = "A team's cycles; type picks the current, previous or next one.";
      access = Tool.Reads;
      fields = [ By_fields.required "teamId" `String "Team id"; By_fields.optional "type" (`Choice [ "current"; "previous"; "next" ]) "Which cycle" ];
      run =
        (fun arguments ->
          let* team = By_fields.given arguments "teamId" in
          let* () = if same team team_key || same team team_name then Ok () else Error (Tool.unknown "team" (`String team)) in
          let phase = function World.Linear.Previous -> "previous" | Current -> "current" | Next -> "next" in
          Ok
            (`Assoc
               [
                 ( "cycles",
                   `List
                     (List.filter_map
                        (fun (cycle : World.Linear.cycle) ->
                          if Option.fold ~none:true ~some:(String.equal (phase cycle.phase)) (By_fields.text arguments "type") then
                            let inside = List.filter (fun (issue : World.Linear.issue) -> issue.cycle = Some cycle.number) !issues in
                            let finished =
                              List.filter
                                (fun (issue : World.Linear.issue) ->
                                  Option.fold ~none:false ~some:(fun (status : World.Linear.status) -> status.kind = World.Linear.Completed) (status_of issue.status))
                                inside
                            in
                            Some
                              (`Assoc
                                 [
                                   ("id", `String (cycle_id cycle));
                                   ("number", `Int cycle.number);
                                   ("name", `String cycle.name);
                                   ("startsAt", `String (cycle.starts ^ "T00:00:00.000Z"));
                                   ("endsAt", `String (cycle.ends ^ "T00:00:00.000Z"));
                                   ("isActive", `Bool (cycle.phase = World.Linear.Current));
                                   ("issueCount", `Int (List.length inside));
                                   ("completedIssueCount", `Int (List.length finished));
                                 ])
                          else None)
                        world.cycles) );
               ]));
    };
    {
      name = "list_projects";
      about = "Projects with their lead, state and target date.";
      access = Tool.Reads;
      fields = [ By_fields.optional "team" `String "Team name, key or id"; limit ];
      run =
        (fun arguments ->
          let* () = team_given arguments in
          Ok
            (`Assoc
               [
                 ( "projects",
                   `List
                     (List.map
                        (fun (project : World.Linear.project) ->
                          `Assoc
                            [
                              ("id", `String (project_id project));
                              ("name", `String project.name);
                              ("summary", `String project.summary);
                              ("state", `String project.state);
                              ("targetDate", `String project.target);
                              ("lead", `Assoc [ ("id", `String (user_id project.lead)); ("name", `String project.lead) ]);
                            ])
                        world.projects) );
               ]));
    };
    {
      name = "list_issues";
      about = "Issues, newest change first; filter by team, state, assignee (\"me\" is you), project, cycle, label or a text query.";
      access = Tool.Reads;
      fields =
        [
          By_fields.optional "query" `String "Text in the title or description";
          By_fields.optional "team" `String "Team name, key or id";
          By_fields.optional "state" `String "Status name, type or id";
          By_fields.optional "assignee" `String "A person's name or id, or \"me\"";
          By_fields.optional "project" `String "Project name or id";
          By_fields.optional "cycle" `String "Cycle name, number or id";
          By_fields.optional "label" `String "Label name";
          limit;
        ];
      run =
        (fun arguments ->
          let* () = team_given arguments in
          let filter key resolve keeps =
            Option.fold ~none:(Ok (fun _ -> true)) ~some:(fun wanted -> Result.map keeps (resolve wanted)) (By_fields.text arguments key)
          in
          let* assigned = filter "assignee" person (fun name (issue : World.Linear.issue) -> issue.assignee = Some name) in
          let* cycled = filter "cycle" cycle_named (fun (cycle : World.Linear.cycle) (issue : World.Linear.issue) -> issue.cycle = Some cycle.number) in
          let* projected =
            filter "project" project_named (fun (project : World.Linear.project) (issue : World.Linear.issue) -> issue.project = Some project.name)
          in
          let stated =
            Option.fold
              ~none:(fun _ -> true)
              ~some:(fun wanted (issue : World.Linear.issue) ->
                same issue.status wanted
                || Option.fold ~none:false
                     ~some:(fun (status : World.Linear.status) -> status_id status = wanted || kind_name status.kind = String.lowercase_ascii wanted)
                     (status_of issue.status))
              (By_fields.text arguments "state")
          in
          let labelled =
            Option.fold ~none:(fun _ -> true) ~some:(fun wanted (issue : World.Linear.issue) -> List.exists (same wanted) issue.labels) (By_fields.text arguments "label")
          in
          let matching =
            List.filter
              (fun (issue : World.Linear.issue) ->
                assigned issue && cycled issue && projected issue && stated issue && labelled issue
                && Demo_work.searched arguments "query" [ issue.id; issue.title; issue.description ])
              !issues
          in
          let sorted = List.stable_sort (fun (a : World.Linear.issue) (b : World.Linear.issue) -> compare b.updated a.updated) matching in
          let size = By_fields.number arguments "limit" ~default:50 in
          Ok (`Assoc [ ("issues", `List (List.map issue_json (List.filteri (fun i _ -> i < size) sorted))); ("hasNextPage", `Bool (List.length sorted > size)) ]));
    };
    {
      name = "get_issue";
      about = "One issue by its identifier, with its description.";
      access = Tool.Reads;
      fields = [ By_fields.required "id" `String "Identifier, like UI-15" ];
      run = (fun arguments -> Result.map issue_json (found "id" arguments));
    };
    {
      name = "save_issue";
      about = "Create an issue (title and team, no id) or update one by id: title, description, state, assignee (null unassigns), priority 0-4, project, cycle, labels.";
      access = Tool.Changes;
      fields =
        [
          By_fields.optional "id" `String "Identifier of the issue to update; leave out to create";
          By_fields.optional "title" `String "Title";
          By_fields.optional "team" `String "Team name, key or id; needed to create";
          By_fields.optional "description" `String "Markdown";
          By_fields.optional "state" `String "Status name or id";
          By_fields.optional "assignee" `String "A person's name or id, \"me\", or null";
          By_fields.optional "priority" `Integer "0 none, 1 urgent, 2 high, 3 medium, 4 low";
          By_fields.optional "project" `String "Project name or id";
          By_fields.optional "cycle" `String "Cycle name, number or id";
          By_fields.optional "labels" `Strings "Label names";
        ];
      run =
        (fun arguments ->
          match By_fields.text arguments "id" with
          | Some _ ->
              let* issue = found "id" arguments in
              let* changed = saved arguments issue in
              issues := List.map (fun (other : World.Linear.issue) -> if other.id = changed.id then changed else other) !issues;
              Ok (issue_json changed)
          | None ->
              let* title = By_fields.given arguments "title" in
              let* _ = By_fields.given arguments "team" in
              let* () = team_given arguments in
              let number (issue : World.Linear.issue) =
                Option.value ~default:0 (Option.bind (List.nth_opt (String.split_on_char '-' issue.id) 1) int_of_string_opt)
              in
              let first =
                Option.fold ~none:"Backlog"
                  ~some:(fun (status : World.Linear.status) -> status.name)
                  (List.find_opt (fun (status : World.Linear.status) -> status.kind = World.Linear.Unstarted) world.statuses)
              in
              let* created =
                saved arguments
                  {
                    World.Linear.id = Printf.sprintf "%s-%d" team_key (1 + List.fold_left (fun most issue -> max most (number issue)) 0 !issues);
                    title;
                    status = first;
                    assignee = None;
                    priority = 0;
                    project = None;
                    cycle = None;
                    labels = [];
                    created = now ();
                    updated = now ();
                    description = "";
                    comments = [];
                  }
              in
              issues := !issues @ [ created ];
              Ok (issue_json created));
    };
    {
      name = "list_comments";
      about = "The comments on an issue, oldest first.";
      access = Tool.Reads;
      fields = [ By_fields.required "issueId" `String "Issue identifier" ];
      run =
        (fun arguments ->
          Result.map
            (fun (issue : World.Linear.issue) -> `Assoc [ ("comments", `List (List.mapi (comment_json issue) issue.comments)) ])
            (found "issueId" arguments));
    };
    {
      name = "save_comment";
      about = "Comment on an issue.";
      access = Tool.Changes;
      fields = [ By_fields.required "issueId" `String "Issue identifier"; By_fields.required "body" `String "Markdown" ];
      run =
        (fun arguments ->
          let* issue = found "issueId" arguments in
          let* body = By_fields.given arguments "body" in
          let comment = { World.Linear.author = world.me; created = now (); body } in
          let changed = { issue with comments = issue.comments @ [ comment ]; updated = now () } in
          issues := List.map (fun (other : World.Linear.issue) -> if other.id = changed.id then changed else other) !issues;
          Ok (comment_json changed (List.length issue.comments) comment));
    };
  ]

let servers (world : World.t) : (string * (unit -> By_fields.t list)) list = [ ("linear", fun () -> linear world.linear) ]
