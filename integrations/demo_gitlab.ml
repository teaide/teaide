open Jsonkit.Primitives

module Wire = struct
  type author = {
    username : string;
    name : string;
  }
  [@@deriving to_json]

  type note = {
    id : string;
    body : string;
    author : author;
    created_at : string; [@key "createdAt"]
    system : bool;
  }
  [@@deriving to_json]

  type projects = {
    projects : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type project = {
    id : int;
    name : string;
    full_path : string; [@key "fullPath"]
    path_with_namespace : string;
    default_branch : string; [@key "defaultBranch"]
    visibility : string;
    web_url : string; [@key "webUrl"]
  }
  [@@deriving to_json]


  type merge_diff = {
    old_path : string;
    new_path : string;
    additions : int;
    deletions : int;
    diff : string;
  }
  [@@deriving to_json]

  type approvals = {
    approved : bool;
    approvals_required : int; [@key "approvalsRequired"]
    approvals_left : int; [@key "approvalsLeft"]
    approved_by : author list; [@key "approvedBy"]
  }
  [@@deriving to_json]

  type pipeline = {
    status : string;
    diff_head_sha : string;
  }
  [@@deriving to_json]

  type job = {
    id : int;
    name : string;
    stage : string;
    status : string;
    duration : int;
    pipeline_id : int;
    branch : string; [@key "ref"]
    web_url : string;
    log : string option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type pipeline_info = {
    id : int;
    iid : int;
    project_id : int;
    branch : string; [@key "ref"]
    sha : string;
    status : string;
    source : string;
    duration : int;
    created_at : string;
    updated_at : string;
    user : author;
    web_url : string;
    jobs : job list option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type merge_request = {
    id : string;
    iid : int;
    title : string;
    state : string;
    draft : bool;
    author : author;
    source_branch : string; [@key "sourceBranch"]
    target_branch : string; [@key "targetBranch"]
    labels : string list;
    reviewers : author list;
    detailed_merge_status : string; [@key "detailedMergeStatus"]
    created_at : string; [@key "createdAt"]
    updated_at : string; [@key "updatedAt"]
    web_url : string; [@key "webUrl"]
    project_path : string; [@key "projectPath"]
    description : string option; [@option] [@drop_default]
    diff_head_sha : string option; [@key "diffHeadSha"] [@option] [@drop_default]
    diffs : merge_diff list option; [@option] [@drop_default]
    notes : note list option; [@option] [@drop_default]
    pipelines : pipeline_info list option; [@option] [@drop_default]
    approvals : approvals option; [@option] [@drop_default]
    status : string option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type merge_requests = { merge_requests : merge_request list } [@@deriving to_json]

  type issue = {
    id : string;
    iid : int;
    title : string;
    state : string;
    work_item_type : string; [@key "workItemType"]
    reference : string;
    author : author;
    assignees : author list;
    labels : string list;
    created_at : string; [@key "createdAt"]
    updated_at : string; [@key "updatedAt"]
    web_url : string; [@key "webUrl"]
    description : string option; [@option] [@drop_default]
    notes : note list option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type work_items = { work_items : issue list } [@@deriving to_json]

end

let gitlab (world : World.Gitlab.t) =
  let merge_requests = ref world.merge_requests and pipelines = ref world.pipelines and issues = ref world.issues in
  let ( let* ) = Result.bind in
  let web = "https://gitlab.com/" ^ world.repository in
  let now () =
    let at = Unix.gmtime (Unix.time ()) in
    Printf.sprintf "%04d-%02d-%02dT%02d:%02d" (at.tm_year + 1900) (at.tm_mon + 1) at.tm_mday at.tm_hour at.tm_min
  in
  let stamp time = time ^ ":00Z" in
  let user name : Wire.author = { username = String.lowercase_ascii name; name } in
  let project arguments key =
    let* given = By_fields.given arguments key in
    if given = world.repository || given = "1" then Ok () else Error (Tool.unknown "project" (`Named given))
  in
  let run_name = function
    | World.Gitlab.Created -> "created"
    | Running -> "running"
    | Success -> "success"
    | Failed -> "failed"
    | Canceled -> "canceled"
    | Skipped -> "skipped"
  in
  let merge_state_name = function World.Gitlab.Opened -> "opened" | Merged -> "merged" | Closed -> "closed" in
  let issue_state_name = function World.Gitlab.Issue_opened -> "opened" | Issue_closed -> "closed" in
  let sha (request : World.Gitlab.merge_request) =
    let digest = Digest.to_hex (Digest.string (request.source ^ request.title)) in
    digest ^ String.sub digest 0 8
  in
  let note_info prefix index (note : World.Gitlab.note) : Wire.note =
    { id = Printf.sprintf "%s-%d" prefix (index + 1); body = note.body; author = user note.author; created_at = stamp note.created; system = false }
  in
  let note_json prefix index given = (Wire.note_to_json (note_info prefix index given) :> Yojson.Safe.t) in
  let pipeline_info (pipeline : World.Gitlab.pipeline) : Wire.pipeline_info =
    {
      id = pipeline.id;
      iid = pipeline.id mod 1000;
      project_id = 1;
      branch = pipeline.branch;
      sha = Digest.to_hex (Digest.string (string_of_int pipeline.id));
      status = run_name pipeline.status;
      source = "push";
      duration = pipeline.seconds;
      created_at = stamp pipeline.created;
      updated_at = stamp pipeline.created;
      user = user pipeline.author;
      web_url = Printf.sprintf "%s/-/pipelines/%d" web pipeline.id;
      jobs = None;
    }
  in
  let job_info (pipeline : World.Gitlab.pipeline) (job : World.Gitlab.job) : Wire.job =
    {
      id = job.id;
      name = job.name;
      stage = job.stage;
      status = run_name job.status;
      duration = job.seconds;
      pipeline_id = pipeline.id;
      branch = pipeline.branch;
      web_url = Printf.sprintf "%s/-/jobs/%d" web job.id;
      log = None;
    }
  in
  let latest branch = List.find_opt (fun (pipeline : World.Gitlab.pipeline) -> pipeline.branch = branch) !pipelines in
  let merge_status (request : World.Gitlab.merge_request) =
    match (request.state, request.approved_by, Option.map (fun (pipeline : World.Gitlab.pipeline) -> pipeline.status) (latest request.source)) with
    | (Merged | Closed), _, _ -> "not_open"
    | Opened, [], _ -> "not_approved"
    | Opened, _ :: _, Some Failed -> "ci_must_pass"
    | Opened, _ :: _, Some (Running | Created) -> "ci_still_running"
    | Opened, _ :: _, (Some (Success | Canceled | Skipped) | None) -> "mergeable"
  in
  let request_info (request : World.Gitlab.merge_request) : Wire.merge_request =
    {
      id = Printf.sprintf "gid://gitlab/MergeRequest/%d" (1000 + request.iid);
      iid = request.iid;
      title = request.title;
      state = merge_state_name request.state;
      draft = false;
      author = user request.author;
      source_branch = request.source;
      target_branch = request.target;
      labels = request.labels;
      reviewers = List.map user request.reviewers;
      detailed_merge_status = merge_status request;
      created_at = stamp request.created;
      updated_at = stamp request.updated;
      web_url = Printf.sprintf "%s/-/merge_requests/%d" web request.iid;
      project_path = world.repository;
      description = None;
      diff_head_sha = None;
      diffs = None;
      notes = None;
      pipelines = None;
      approvals = None;
      status = None;
    }
  in
  let request arguments =
    let* () = project arguments "project_id" in
    let* iid = By_fields.given_number arguments "merge_request_iid" in
    Option.to_result ~none:(Tool.unknown "merge_request" (`Numbered iid)) (List.find_opt (fun (request : World.Gitlab.merge_request) -> request.iid = iid) !merge_requests)
  in
  let kept (changed : World.Gitlab.merge_request) =
    merge_requests := List.map (fun (request : World.Gitlab.merge_request) -> if request.iid = changed.iid then changed else request) !merge_requests;
    changed
  in
  let pipeline arguments =
    let* id = By_fields.given_number arguments "pipeline_id" in
    Option.to_result ~none:(Tool.unknown "pipeline" (`Numbered id)) (List.find_opt (fun (pipeline : World.Gitlab.pipeline) -> pipeline.id = id) !pipelines)
  in
  let issue_info (issue : World.Gitlab.issue) : Wire.issue =
    {
      id = Printf.sprintf "gid://gitlab/WorkItem/%d" (2000 + issue.iid);
      iid = issue.iid;
      title = issue.title;
      state = issue_state_name issue.state;
      work_item_type = "Issue";
      reference = Printf.sprintf "%s#%d" world.repository issue.iid;
      author = user issue.author;
      assignees = List.map user (Option.to_list issue.assignee);
      labels = issue.labels;
      created_at = stamp issue.created;
      updated_at = stamp issue.created;
      web_url = Printf.sprintf "%s/-/work_items/%d" web issue.iid;
      description = None;
      notes = None;
    }
  in
  let issue arguments =
    let* () = project arguments "project_id" in
    let* iid = By_fields.given_number arguments "work_item_iid" in
    Option.to_result ~none:(Tool.unknown "work_item" (`Numbered iid)) (List.find_opt (fun (issue : World.Gitlab.issue) -> issue.iid = iid) !issues)
  in
  let included arguments facet =
    match By_fields.field arguments "include" with Some (`List facets) -> List.mem (`String facet) facets | Some (`String given) -> given = facet | _ -> false
  in
  let invalid key value = Error { Tool.code = "invalid_argument"; id = Tool.Named key; text = Printf.sprintf "%s cannot be %s" key value } in
  let project_field = By_fields.required "project_id" `String "Project id or full path" in
  let request_field = By_fields.required "merge_request_iid" `Integer "The merge request's iid" in
  [
    {
      By_fields.name = "list_projects";
      about = "Projects you are a member of.";
      access = Tool.Reads;
      fields = [ By_fields.optional "search" `String "Name, path or description" ];
      run =
        (fun _ ->
          Ok
            (Wire.projects_to_json {
                projects = Derived.Foreign.taken (`List
                     [
                       (Wire.project_to_json {
                           id = 1;
                           name = (List.fold_left (fun _ part -> part) world.repository (String.split_on_char '/' world.repository));
                           full_path = world.repository;
                           path_with_namespace = world.repository;
                           default_branch = "main";
                           visibility = "private";
                           web_url = web;
                         } :> Yojson.Safe.t);
                     ]);
              } :> Yojson.Safe.t));
    };
    {
      name = "list_merge_requests";
      about = "Merge requests of a project, newest first.";
      access = Tool.Reads;
      fields =
        [
          project_field;
          By_fields.optional "state" (`Choice [ "opened"; "closed"; "merged"; "all" ]) "Which ones; all by default";
          By_fields.optional "search" `String "Text in the title or description";
          By_fields.optional "author_username" `String "Author";
          By_fields.optional "first" `Integer "How many, 20 by default";
        ];
      run =
        (fun arguments ->
          let* () = project arguments "project_id" in
          let state = Option.value ~default:"all" (By_fields.text arguments "state") in
          let keeps (request : World.Gitlab.merge_request) =
            (state = "all" || state = merge_state_name request.state)
            && Demo_work.searched arguments "search" [ request.title; request.description ]
            && Option.fold ~none:true ~some:(String.equal (String.lowercase_ascii request.author)) (By_fields.text arguments "author_username")
          in
          Ok (Wire.merge_requests_to_json {
              merge_requests = List.map request_info (List.filter keeps !merge_requests);
            } :> Yojson.Safe.t));
    };
    {
      name = "get_merge_request";
      about = "One merge request; include adds diffs, notes, pipelines, approvals.";
      access = Tool.Reads;
      fields = [ project_field; request_field; By_fields.optional "include" `Strings "Any of diffs, notes, pipelines, approvals"; By_fields.optional "detail" (`Choice [ "none"; "stats"; "full_patch" ]) "How much of each diff" ];
      run =
        (fun arguments ->
          let* found = request arguments in
          let facet name value = if included arguments name then Some (value ()) else None in
          Ok
            (Wire.merge_request_to_json
               {
                 (request_info found) with
                 description = Some found.description;
                 diff_head_sha = Some (sha found);
                 diffs =
                   facet "diffs" (fun () ->
                       List.map
                         (fun (change : World.Gitlab.change) : Wire.merge_diff ->
                           { old_path = change.path; new_path = change.path; additions = change.additions; deletions = change.deletions; diff = change.patch })
                         found.changes);
                 notes = facet "notes" (fun () -> List.mapi (note_info (Printf.sprintf "mr-%d" found.iid)) found.notes);
                 pipelines =
                   facet "pipelines" (fun () ->
                       List.filter_map (fun (pipeline : World.Gitlab.pipeline) -> if pipeline.branch = found.source then Some (pipeline_info pipeline) else None) !pipelines);
                 approvals =
                   facet "approvals" (fun () ->
                       { Wire.approved = (found.approved_by <> []); approvals_required = 1; approvals_left = (if found.approved_by = [] then 1 else 0);
                         approved_by = List.map user found.approved_by });
               }
              :> Yojson.Safe.t));
    };
    {
      name = "save_merge_request_review";
      about = "One review operation on a merge request: create_note with a body, approve or unapprove.";
      access = Tool.Changes;
      fields =
        [
          project_field;
          request_field;
          By_fields.required "method" (`Choice [ "create_note"; "approve"; "unapprove" ]) "What to do";
          By_fields.optional "body" `String "The comment, for create_note";
          By_fields.optional "sha" `String "The head SHA the approval is for";
        ];
      run =
        (fun arguments ->
          let* found = request arguments in
          let* operation = By_fields.given arguments "method" in
          let guarded () =
            Option.fold ~none:(Ok ()) ~some:(fun given -> if given = sha found then Ok () else invalid "sha" given) (By_fields.text arguments "sha")
          in
          match operation with
          | "create_note" ->
              let* body = By_fields.given arguments "body" in
              let note = { World.Gitlab.author = world.me; created = now (); body } in
              let changed = kept { found with notes = found.notes @ [ note ]; updated = now () } in
              Ok (note_json (Printf.sprintf "mr-%d" changed.iid) (List.length found.notes) note)
          | "approve" ->
              let* () = guarded () in
              if List.mem world.me found.approved_by then Ok (Wire.pipeline_to_json {
                  status = "already_approved";
                  diff_head_sha = (sha found);
                } :> Yojson.Safe.t)
              else
                let changed = kept { found with approved_by = found.approved_by @ [ world.me ]; updated = now () } in
                Ok (Wire.pipeline_to_json {
                    status = "approved";
                    diff_head_sha = (sha changed);
                  } :> Yojson.Safe.t)
          | "unapprove" ->
              if List.mem world.me found.approved_by then
                let changed = kept { found with approved_by = List.filter (fun name -> name <> world.me) found.approved_by; updated = now () } in
                Ok (Wire.pipeline_to_json {
                    status = "unapproved";
                    diff_head_sha = (sha changed);
                  } :> Yojson.Safe.t)
              else Ok (Wire.pipeline_to_json {
                  status = "not_approved";
                  diff_head_sha = (sha found);
                } :> Yojson.Safe.t)
          | other -> invalid "method" other);
    };
    {
      name = "accept_merge_request";
      about = "Merge a merge request whose head is still the given SHA.";
      access = Tool.Changes;
      fields = [ project_field; request_field; By_fields.required "sha" `String "The head SHA from get_merge_request's diffHeadSha"; By_fields.optional "squash" `Boolean "Squash the commits" ];
      run =
        (fun arguments ->
          let* found = request arguments in
          let* given = By_fields.given arguments "sha" in
          let* () = if given = sha found then Ok () else invalid "sha" given in
          match (found.state, merge_status found) with
          | Merged, _ -> Ok (Wire.merge_request_to_json { (request_info found) with status = Some "already_merged" } :> Yojson.Safe.t)
          | Opened, "mergeable" -> Ok (Wire.merge_request_to_json { (request_info (kept { found with state = Merged; updated = now () })) with status = Some "merged" } :> Yojson.Safe.t)
          | (Opened | Closed), status -> Error { Tool.code = "not_mergeable"; id = Tool.Named status; text = "The merge request cannot be merged: " ^ status });
    };
    {
      name = "save_merge_request";
      about = "Create a merge request (title, source_branch, target_branch), or update one by merge_request_iid: title, description, state_event close or reopen.";
      access = Tool.Changes;
      fields =
        [
          project_field;
          By_fields.optional "merge_request_iid" `Integer "The merge request to update; leave out to create";
          By_fields.optional "title" `String "Title";
          By_fields.optional "source_branch" `String "Source branch, to create";
          By_fields.optional "target_branch" `String "Target branch, to create";
          By_fields.optional "description" `String "Markdown";
          By_fields.optional "state_event" (`Choice [ "close"; "reopen" ]) "Close or reopen, on update";
        ];
      run =
        (fun arguments ->
          let* () = project arguments "project_id" in
          match By_fields.field arguments "merge_request_iid" with
          | None | Some `Null ->
              let* title = By_fields.given arguments "title" in
              let* source = By_fields.given arguments "source_branch" in
              let* target = By_fields.given arguments "target_branch" in
              let created : World.Gitlab.merge_request =
                {
                  iid = 1 + List.fold_left (fun most (request : World.Gitlab.merge_request) -> max most request.iid) 0 !merge_requests;
                  title;
                  author = world.me;
                  state = Opened;
                  source;
                  target;
                  issue = "";
                  description = Option.value ~default:"" (By_fields.text arguments "description");
                  labels = [];
                  reviewers = [];
                  approved_by = [];
                  changes = [];
                  notes = [];
                  created = now ();
                  updated = now ();
                }
              in
              merge_requests := created :: !merge_requests;
              Ok (Wire.merge_request_to_json (request_info created) :> Yojson.Safe.t)
          | _ ->
              let* found = request arguments in
              let* state =
                match (By_fields.text arguments "state_event", found.state) with
                | None, state -> Ok state
                | Some "close", Opened -> Ok World.Gitlab.Closed
                | Some "reopen", Closed -> Ok World.Gitlab.Opened
                | Some event, (Opened | Merged | Closed) -> invalid "state_event" event
              in
              let changed =
                kept
                  { found with state; title = Option.value ~default:found.title (By_fields.text arguments "title");
                    description = Option.value ~default:found.description (By_fields.text arguments "description"); updated = now () }
              in
              Ok (Wire.merge_request_to_json (request_info changed) :> Yojson.Safe.t));
    };
    {
      name = "list_pipelines";
      about = "A project's pipelines, newest first.";
      access = Tool.Reads;
      fields =
        [
          By_fields.required "id" `String "Project id or full path";
          By_fields.optional "ref" `String "Branch or tag";
          By_fields.optional "status" `String "running, success, failed, canceled…";
          By_fields.optional "per_page" `Integer "How many, 20 by default";
        ];
      run =
        (fun arguments ->
          let* () = project arguments "id" in
          let keeps (pipeline : World.Gitlab.pipeline) =
            Option.fold ~none:true ~some:(String.equal pipeline.branch) (By_fields.text arguments "ref")
            && Option.fold ~none:true ~some:(String.equal (run_name pipeline.status)) (By_fields.text arguments "status")
          in
          let size = By_fields.number arguments "per_page" ~default:20 in
          Ok (list_to_json Wire.pipeline_info_to_json (List.map pipeline_info (List.filteri (fun i _ -> i < size) (List.filter keeps !pipelines))) : Yojson.Basic.t :> Yojson.Safe.t));
    };
    {
      name = "get_pipeline";
      about = "One pipeline; include jobs adds its jobs in stage order.";
      access = Tool.Reads;
      fields = [ By_fields.required "id" `String "Project id or full path"; By_fields.required "pipeline_id" `Integer "Pipeline id"; By_fields.optional "include" `Strings "jobs" ];
      run =
        (fun arguments ->
          let* () = project arguments "id" in
          let* found = pipeline arguments in
          let jobs = if included arguments "jobs" then Some (List.map (job_info found) found.jobs) else None in
          Ok (Wire.pipeline_info_to_json { (pipeline_info found) with jobs } :> Yojson.Safe.t));
    };
    {
      name = "get_job";
      about = "One job; include log adds its log.";
      access = Tool.Reads;
      fields = [ By_fields.required "id" `String "Project id or full path"; By_fields.required "job_id" `Integer "Job id"; By_fields.optional "include" `Strings "log" ];
      run =
        (fun arguments ->
          let* () = project arguments "id" in
          let* id = By_fields.given_number arguments "job_id" in
          Option.to_result ~none:(Tool.unknown "job" (`Numbered id))
            (List.find_map
               (fun (pipeline : World.Gitlab.pipeline) ->
                 Option.map
                   (fun (job : World.Gitlab.job) ->
                     let log = if included arguments "log" then Some (String.concat "\n" job.log) else None in
                     (Wire.job_to_json { (job_info pipeline job) with log } :> Yojson.Safe.t))
                   (List.find_opt (fun (job : World.Gitlab.job) -> job.id = id) pipeline.jobs))
               !pipelines));
    };
    {
      name = "save_pipeline";
      about = "Retry the failed and canceled jobs of a pipeline, or cancel a running one.";
      access = Tool.Changes;
      fields =
        [ project_field; By_fields.required "pipeline_id" `Integer "Pipeline id"; By_fields.required "action" (`Choice [ "retry"; "cancel" ]) "What to do with it" ];
      run =
        (fun arguments ->
          let* () = project arguments "project_id" in
          let* found = pipeline arguments in
          let* action = By_fields.given arguments "action" in
          let* changed =
            match (action, found.status) with
            | "retry", (Failed | Canceled) ->
                let jobs, _ =
                  List.fold_left
                    (fun (jobs, started) (job : World.Gitlab.job) ->
                      match (job.status, started) with
                      | (Failed | Canceled), `Not_yet -> (jobs @ [ { job with status = Running; seconds = 0; log = [ "$ make " ^ job.name ] } ], `Started)
                      | (Failed | Canceled | Skipped), `Started -> (jobs @ [ { job with status = Created; seconds = 0; log = [] } ], `Started)
                      | (Created | Running | Success | Skipped), (`Not_yet | `Started) -> (jobs @ [ job ], started))
                    ([], `Not_yet) found.jobs
                in
                Ok { found with status = World.Gitlab.Running; created = now (); jobs }
            | "cancel", (Running | Created) ->
                Ok
                  {
                    found with
                    status = World.Gitlab.Canceled;
                    jobs =
                      List.map
                        (fun (job : World.Gitlab.job) -> match job.status with Running | Created -> { job with status = World.Gitlab.Canceled } | Success | Failed | Canceled | Skipped -> job)
                        found.jobs;
                  }
            | ("retry" | "cancel"), status -> Error { Tool.code = "not_" ^ action ^ "able"; id = Tool.Named (run_name status); text = "A " ^ run_name status ^ " pipeline cannot take " ^ action }
            | other, _ -> invalid "action" other
          in
          pipelines := List.map (fun (other : World.Gitlab.pipeline) -> if other.id = changed.id then changed else other) !pipelines;
          Ok (Wire.pipeline_info_to_json (pipeline_info changed) :> Yojson.Safe.t));
    };
    {
      name = "list_work_items";
      about = "Issues and other work items of a project, newest first.";
      access = Tool.Reads;
      fields =
        [ project_field; By_fields.optional "state" (`Choice [ "opened"; "closed"; "all" ]) "Which ones; all by default"; By_fields.optional "search" `String "Text in the title or description" ];
      run =
        (fun arguments ->
          let* () = project arguments "project_id" in
          let state = Option.value ~default:"all" (By_fields.text arguments "state") in
          Ok
            (Wire.work_items_to_json {
                work_items =
                     (List.filter_map
                        (fun (issue : World.Gitlab.issue) ->
                          if (state = "all" || state = issue_state_name issue.state) && Demo_work.searched arguments "search" [ issue.title; issue.description ] then
                            Some (issue_info issue)
                          else None)
                        !issues);
              } :> Yojson.Safe.t));
    };
    {
      name = "get_work_item";
      about = "One work item with its description; include notes adds the comments.";
      access = Tool.Reads;
      fields = [ project_field; By_fields.required "work_item_iid" `Integer "The work item's iid"; By_fields.optional "include" `Strings "notes" ];
      run =
        (fun arguments ->
          let* found = issue arguments in
          let notes = if included arguments "notes" then Some (List.mapi (note_info (Printf.sprintf "wi-%d" found.iid)) found.notes) else None in
          Ok (Wire.issue_to_json { (issue_info found) with description = Some found.description; notes } :> Yojson.Safe.t));
    };
    {
      name = "save_work_item";
      about = "Create a work item (title and type_name), or update one by work_item_iid: title, description, state opened or closed.";
      access = Tool.Changes;
      fields =
        [
          project_field;
          By_fields.optional "work_item_iid" `Integer "The work item to update; leave out to create";
          By_fields.optional "title" `String "Title";
          By_fields.optional "type_name" `String "Issue or Task, to create";
          By_fields.optional "description" `String "Markdown";
          By_fields.optional "state" (`Choice [ "opened"; "closed" ]) "On update";
          By_fields.optional "labels" `Strings "Labels, on create";
        ];
      run =
        (fun arguments ->
          let* () = project arguments "project_id" in
          match By_fields.field arguments "work_item_iid" with
          | None | Some `Null ->
              let* title = By_fields.given arguments "title" in
              let* _ = By_fields.given arguments "type_name" in
              let created : World.Gitlab.issue =
                {
                  iid = 1 + List.fold_left (fun most (issue : World.Gitlab.issue) -> max most issue.iid) 0 !issues;
                  title;
                  state = Issue_opened;
                  author = world.me;
                  assignee = None;
                  labels =
                    (match By_fields.field arguments "labels" with
                    | Some (`List labels) -> List.filter_map (function `String label -> Some label | _ -> None) labels
                    | Some _ | None -> []);
                  created = now ();
                  description = Option.value ~default:"" (By_fields.text arguments "description");
                  notes = [];
                }
              in
              issues := created :: !issues;
              Ok (Wire.issue_to_json (issue_info created) :> Yojson.Safe.t)
          | _ ->
              let* found = issue arguments in
              let* state =
                match By_fields.text arguments "state" with
                | None -> Ok found.state
                | Some "opened" -> Ok World.Gitlab.Issue_opened
                | Some "closed" -> Ok World.Gitlab.Issue_closed
                | Some other -> invalid "state" other
              in
              let changed =
                {
                  found with
                  state;
                  title = Option.value ~default:found.title (By_fields.text arguments "title");
                  description = Option.value ~default:found.description (By_fields.text arguments "description");
                }
              in
              issues := List.map (fun (other : World.Gitlab.issue) -> if other.iid = changed.iid then changed else other) !issues;
              Ok (Wire.issue_to_json (issue_info changed) :> Yojson.Safe.t));
    };
    {
      name = "save_note";
      about = "Comment on a work item or a merge request.";
      access = Tool.Changes;
      fields =
        [
          project_field;
          By_fields.optional "work_item_iid" `Integer "The work item to comment on";
          By_fields.optional "merge_request_iid" `Integer "The merge request to comment on";
          By_fields.required "body" `String "Markdown";
        ];
      run =
        (fun arguments ->
          let* body = By_fields.given arguments "body" in
          let note = { World.Gitlab.author = world.me; created = now (); body } in
          match By_fields.field arguments "merge_request_iid" with
          | None | Some `Null ->
              let* found = issue arguments in
              issues := List.map (fun (other : World.Gitlab.issue) -> if other.iid = found.iid then { found with notes = found.notes @ [ note ] } else other) !issues;
              Ok (note_json (Printf.sprintf "wi-%d" found.iid) (List.length found.notes) note)
          | _ ->
              let* found = request arguments in
              let changed = kept { found with notes = found.notes @ [ note ]; updated = now () } in
              Ok (note_json (Printf.sprintf "mr-%d" changed.iid) (List.length found.notes) note));
    };
  ]

let servers (world : World.t) : (string * (unit -> By_fields.t list)) list = [ ("gitlab", fun () -> gitlab world.gitlab) ]
