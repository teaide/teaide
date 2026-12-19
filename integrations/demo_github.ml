open Jsonkit.Primitives

module Wire = struct
  type profile_details = {
    name : string;
    company : string;
  }
  [@@deriving to_json]

  type user = {
    login : string;
    type_ : string; [@key "type"]
    id : int;
    profile_url : string;
    avatar_url : string;
    details : profile_details option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type repo_ref = {
    id : int;
    name : string;
    full_name : string;
    private_ : bool; [@key "private"]
    html_url : string;
  }
  [@@deriving to_json]

  type issue_comment = {
    id : int;
    body : string;
    html_url : string;
    user : Derived.Foreign.t;
    author_association : string;
    created_at : string;
    updated_at : string;
  }
  [@@deriving to_json]

  type branch_repo = {
    full_name : string;
    description : string;
  }
  [@@deriving to_json]

  type tree_entry = {
    type_ : string; [@key "type"]
    name : string;
    path : string;
    sha : string;
    size : int;
    html_url : string;
  }
  [@@deriving to_json]

  type commit_identity = {
    name : string;
    email : string;
    date : string;
  }
  [@@deriving to_json]

  type commit_detail = {
    message : string;
    author : Derived.Foreign.t;
    committer : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type job = {
    id : int;
    run_id : int;
    name : string;
    workflow_name : Derived.Foreign.t;
    status : Derived.Foreign.t;
    conclusion : Derived.Foreign.t;
    head_branch : Derived.Foreign.t;
    head_sha : Derived.Foreign.t;
    html_url : string;
    run_attempt : int;
    runner_name : string;
    labels : Derived.Foreign.t;
    steps : Derived.Foreign.t;
    created_at : Derived.Foreign.t;
    started_at : string;
    completed_at : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type head_commit = {
    message : string;
  }
  [@@deriving to_json]

  type search_results = {
    total_count : int;
    incomplete_results : bool;
    items : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type review_thread = {
    id : string;
    is_resolved : bool;
    is_outdated : bool;
    is_collapsed : bool;
    comments : Derived.Foreign.t;
    total_count : int;
  }
  [@@deriving to_json]

  type thread_comment = {
    body : string;
    path : string;
    line : int;
    original_line : int;
    side : string;
    author : string;
    created_at : string;
    updated_at : string;
    html_url : string;
  }
  [@@deriving to_json]

  type pull_review = {
    id : int;
    state : string;
    body : string;
    html_url : string;
    user : Derived.Foreign.t;
    commit_id : string;
    submitted_at : string;
    author_association : string;
  }
  [@@deriving to_json]

  type check_app = {
    slug : string;
    name : string;
  }
  [@@deriving to_json]

  type notification_subject = {
    title : string;
    type_ : string; [@key "type"]
    url : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type field_option = {
    id : string;
    name : string;
    color : string;
  }
  [@@deriving to_json]

  type project_card = {
    id : int;
    node_id : string;
    content_type : string;
    content : Derived.Foreign.t;
    fields : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type card_title_field = {
    id : int;
    name : string;
    data_type : string;
    value : string;
  }
  [@@deriving to_json]

  type card_select_field = {
    id : int;
    name : string;
    data_type : string;
    value : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type repository = {
    id : int;
    name : string;
    full_name : string;
    description : string;
    html_url : string;
    homepage : string;
    language : string;
    stargazers_count : int;
    forks_count : int;
    subscribers_count : int;
    watchers_count : int;
    open_issues_count : int;
    updated_at : string;
    created_at : string;
    topics : Derived.Foreign.t;
    private_ : bool; [@key "private"]
    fork : bool;
    archived : bool;
    default_branch : string;
  }
  [@@deriving to_json]

  type file_content = {
    text : string;
    resources : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type file_resource = {
    uri : string;
    mime_type : string; [@key "mimeType"]
    text : string;
  }
  [@@deriving to_json]

  type tree = {
    sha : string;
    truncated : bool;
    tree : Derived.Foreign.t;
    tree_sha : string;
    owner : string;
    repo : string;
    recursive : bool;
    count : int;
  }
  [@@deriving to_json]

  type branch = {
    name : string;
    sha : string;
    protected : bool;
  }
  [@@deriving to_json]

  type tag = {
    name : string;
    sha : string;
  }
  [@@deriving to_json]

  type commit_file = {
    filename : string;
    status : string;
  }
  [@@deriving to_json]

  type page_endpoints = {
    has_next_page : bool; [@key "hasNextPage"]
    has_previous_page : bool; [@key "hasPreviousPage"]
    start_cursor : string; [@key "startCursor"]
    end_cursor : string; [@key "endCursor"]
  }
  [@@deriving to_json]

  type references = {
    total_count : int;
    references : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type issue_reference = {
    number : int;
    title : string;
    state : string;
    url : string;
    repository : string;
  }
  [@@deriving to_json]

  type labels = {
    labels : Derived.Foreign.t;
    total_count : int; [@key "totalCount"]
  }
  [@@deriving to_json]

  type label = {
    name : string;
    color : string;
    description : string;
  }
  [@@deriving to_json]

  type created_issue = {
    id : string;
    url : string;
    number : int;
  }
  [@@deriving to_json]

  type comment_link = {
    id : string;
    url : string;
  }
  [@@deriving to_json]

  type label_node = {
    id : string;
    name : string;
    color : string;
    description : string;
  }
  [@@deriving to_json]

  type collaborator = {
    login : string;
    id : int;
    role_name : string;
  }
  [@@deriving to_json]

  type pull_statuses = {
    state : string;
    sha : string;
    total_count : int;
    statuses : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type pull_status = {
    state : string;
    context : string;
    description : string;
    target_url : string;
    created_at : string;
    updated_at : string;
  }
  [@@deriving to_json]

  type check_runs = {
    total_count : int;
    check_runs : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type review_comment_link = {
    id : int;
    url : string;
  }
  [@@deriving to_json]

  type merged_pull = {
    sha : string;
    merged : bool;
    message : string;
  }
  [@@deriving to_json]

  type unmergeable = {
    pull_number : int; [@key "pullNumber"]
    mergeable_state : string;
  }
  [@@deriving to_json]

  type code_match = {
    name : string;
    path : string;
    sha : string;
    repository : string;
    text_matches : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type matched_fragment = {
    fragment : string;
    matches : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type matched_term = {
    text : string;
  }
  [@@deriving to_json]

  type workflows = {
    total_count : int;
    workflows : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type workflow_details = {
    id : int;
    name : string;
    path : string;
    state : string;
    html_url : string;
    created_at : string;
    updated_at : string;
  }
  [@@deriving to_json]

  type workflow_runs = {
    total_count : int;
    workflow_runs : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type jobs = {
    total_count : int;
    jobs : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type artifacts = {
    total_count : int;
    artifacts : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type artifact_run = {
    id : int;
    head_branch : string;
    head_sha : string;
  }
  [@@deriving to_json]

  type workflow = {
    id : int;
    name : string;
    path : string;
    state : string;
  }
  [@@deriving to_json]

  type runner_cost = {
    total_ms : int;
    jobs : int;
  }
  [@@deriving to_json]

  type artifact_url = {
    artifact_id : int;
    download_url : string;
    message : string;
    note : string;
  }
  [@@deriving to_json]

  type run_logs = {
    logs_url : string;
    message : string;
  }
  [@@deriving to_json]

  type run_accepted = {
    message : string;
    run_id : int;
    status : string;
    status_code : int;
  }
  [@@deriving to_json]

  type run_queued = {
    message : string;
    workflow_id : string;
    ref_ : string; [@key "ref"]
    status : string;
    status_code : int;
  }
  [@@deriving to_json]

  type job_log_content = {
    job_id : int;
    job_name : string;
    logs_content : string;
    message : string;
    original_length : int;
  }
  [@@deriving to_json]

  type job_log_url = {
    job_id : int;
    job_name : string;
    logs_url : string;
    message : string;
    note : string;
  }
  [@@deriving to_json]

  type log_format = {
    content : bool;
    urls : bool;
  }
  [@@deriving to_json]

  type discussion_category = {
    id : string;
    name : string;
  }
  [@@deriving to_json]

  type discussion_row = {
    number : int;
    title : string;
    html_url : string;
    created_at : string;
    updated_at : string;
    author : string;
    category : string;
  }
  [@@deriving to_json]

  type category_name = {
    name : string;
  }
  [@@deriving to_json]

  type discussion_reply = {
    id : string;
    body : string;
    author : string;
    created_at : string;
  }
  [@@deriving to_json]

  type comment_node = {
    id : string;
  }
  [@@deriving to_json]

  type page_cursors = {
    has_next_page : bool; [@key "hasNextPage"]
    has_previous_page : bool; [@key "hasPreviousPage"]
    next_cursor : string; [@key "nextCursor"]
    prev_cursor : string; [@key "prevCursor"]
  }
  [@@deriving to_json]

  type projects = {
    method_ : string; [@key "method"]
    projects : Derived.Foreign.t;
    page_info : Derived.Foreign.t; [@key "pageInfo"]
  }
  [@@deriving to_json]

  type project = {
    id : int;
    node_id : string;
    title : string;
    short_description : string;
    number : int;
    public : bool;
    owner_type : string;
    owner : Derived.Foreign.t;
    created_at : string;
    updated_at : string;
  }
  [@@deriving to_json]

  type select_field = {
    id : int;
    name : string;
    data_type : string;
    options : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type project_fields = {
    method_ : string; [@key "method"]
    fields : Derived.Foreign.t;
    page_info : Derived.Foreign.t; [@key "pageInfo"]
  }
  [@@deriving to_json]

  type title_field = {
    id : int;
    name : string;
    data_type : string;
  }
  [@@deriving to_json]

  type project_items = {
    method_ : string; [@key "method"]
    items : Derived.Foreign.t;
    page_info : Derived.Foreign.t; [@key "pageInfo"]
  }
  [@@deriving to_json]

  type project_views = {
    method_ : string; [@key "method"]
    views : Derived.Foreign.t;
    page_info : Derived.Foreign.t; [@key "pageInfo"]
  }
  [@@deriving to_json]

  type project_view = {
    id : string;
    number : int;
    name : string;
    layout : string;
    filter : string;
    visible_fields : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type project_updates = {
    method_ : string; [@key "method"]
    status_updates : Derived.Foreign.t;
    page_info : Derived.Foreign.t; [@key "pageInfo"]
  }
  [@@deriving to_json]

  type invalid_option = {
    field : string;
    value : string;
  }
  [@@deriving to_json]

  type branch_ref = {
    ref_ : string; [@key "ref"]
    sha : string;
    repo : branch_repo;
  }
  [@@deriving to_json]

  type commit = {
    sha : string;
    html_url : string;
    commit : commit_detail;
    author : Derived.Foreign.t;
    committer : Derived.Foreign.t;
    files : commit_file list option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type run = {
    id : int;
    name : Derived.Foreign.t;
    display_title : string;
    workflow_id : int;
    run_number : int;
    run_attempt : int;
    event : string;
    status : Derived.Foreign.t;
    conclusion : Derived.Foreign.t;
    head_branch : string;
    head_sha : string;
    head_commit : head_commit;
    path : Derived.Foreign.t;
    html_url : string;
    pull_requests : Derived.Foreign.t;
    actor : Derived.Foreign.t;
    triggering_actor : Derived.Foreign.t;
    created_at : string;
    updated_at : string;
    run_started_at : string;
  }
  [@@deriving to_json]

  type check_run = {
    id : int;
    name : string;
    status : string;
    conclusion : string;
    html_url : string;
    started_at : string;
    completed_at : string;
    app : check_app;
  }
  [@@deriving to_json]

  type notification = {
    id : string;
    repository : Derived.Foreign.t;
    subject : notification_subject;
    reason : string;
    unread : bool;
    updated_at : string;
    last_read_at : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type issue_page = {
    issues : Derived.Foreign.t;
    total_count : int; [@key "totalCount"]
    page_info : page_endpoints; [@key "pageInfo"]
  }
  [@@deriving to_json]

  type pull_commit = {
    sha : string;
    html_url : string;
    message : string;
    author : commit_identity;
  }
  [@@deriving to_json]

  type review_page = {
    review_threads : Derived.Foreign.t;
    total_count : int; [@key "totalCount"]
    page_info : page_endpoints; [@key "pageInfo"]
  }
  [@@deriving to_json]

  type artifact = {
    id : int;
    name : string;
    size_in_bytes : int;
    expired : bool;
    created_at : string;
    expires_at : string;
    archive_download_url : string;
    workflow_run : artifact_run;
  }
  [@@deriving to_json]

  type runner_costs = {
    ubuntu : runner_cost; [@key "UBUNTU"]
  }
  [@@deriving to_json]

  type failed_jobs = {
    failed_jobs : int;
    logs : Derived.Foreign.t;
    message : string;
    run_id : int;
    total_jobs : int;
    return_format : log_format;
  }
  [@@deriving to_json]

  type discussion_categories = {
    categories : Derived.Foreign.t;
    page_info : page_endpoints; [@key "pageInfo"]
    total_count : int; [@key "totalCount"]
  }
  [@@deriving to_json]

  type discussions = {
    discussions : Derived.Foreign.t;
    page_info : page_endpoints; [@key "pageInfo"]
    total_count : int; [@key "totalCount"]
  }
  [@@deriving to_json]

  type discussion = {
    number : int;
    title : string;
    body : string;
    html_url : string;
    closed : bool;
    is_answered : bool; [@key "isAnswered"]
    created_at : string; [@key "createdAt"]
    category : category_name;
    author : string;
  }
  [@@deriving to_json]

  type discussion_comments = {
    comments : Derived.Foreign.t;
    page_info : page_endpoints; [@key "pageInfo"]
    total_count : int; [@key "totalCount"]
  }
  [@@deriving to_json]

  type run_cost = {
    billable : runner_costs;
    run_duration_ms : int;
  }
  [@@deriving to_json]
  type issue = {
    number : int;
    title : string;
    body : string;
    state : string;
    state_reason : string option; [@option] [@drop_default]
    closed_at : string option; [@option] [@drop_default]
    closed_by : string option; [@option] [@drop_default]
    draft : bool option; [@option] [@drop_default]
    html_url : string;
    user : Derived.Foreign.t;
    author_association : string option; [@option] [@drop_default]
    labels : string list;
    assignees : string list;
    milestone : string option;
    comments : int;
    created_at : string;
    updated_at : string;
    has_parent : bool option; [@option] [@drop_default]
    has_children : bool option; [@option] [@drop_default]
    closed_by_pull_requests : references option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type pull = {
    number : int;
    title : string;
    body : string;
    state : string;
    draft : bool;
    merged : bool;
    mergeable_state : string;
    html_url : string;
    user : Derived.Foreign.t;
    labels : string list;
    assignees : string list;
    requested_reviewers : string list;
    head : branch_ref;
    base : branch_ref;
    additions : int;
    deletions : int;
    changed_files : int;
    commits : int;
    comments : int;
    created_at : string;
    updated_at : string;
    milestone : string option;
    merged_by : string option; [@option] [@drop_default]
    merged_at : string option; [@option] [@drop_default]
    closed_at : string option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type pull_file = {
    filename : string;
    status : string;
    additions : int;
    deletions : int;
    changes : int;
    patch : string;
    previous_filename : string option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type release = {
    id : int;
    tag_name : string;
    name : string;
    body : string;
    html_url : string;
    prerelease : bool;
    draft : bool;
    author : Derived.Foreign.t;
    published_at : string option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type discussion_answer = {
    id : string;
    body : string;
    is_answer : bool; [@key "isAnswer"]
    author : string;
    created_at : string;
    reply_total_count : int; [@key "replyTotalCount"]
    replies : discussion_reply list option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type repository_tree_entry = {
    path : string;
    kind : string; [@key "type"]
    mode : string;
    sha : string;
    url : string;
    size : int option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type check_result = {
    id : int;
    name : string;
    status : Derived.Foreign.t;
    conclusion : Derived.Foreign.t;
    html_url : string;
    started_at : string;
    completed_at : Derived.Foreign.t;
    details_url : string;
    app : check_app;
  }
  [@@deriving to_json]

  type job_step = {
    name : string;
    status : Derived.Foreign.t;
    conclusion : Derived.Foreign.t;
    number : int;
    started_at : string option; [@option] [@drop_default]
    completed_at : string option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type subject = {
    number : int;
    title : string;
    state : string;
    html_url : string;
    repository : string;
    author : string;
    assignees : string list;
    labels : string list;
    draft : bool option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type response = {
    message : string;
    state : string option; [@option] [@drop_default]
    user : Derived.Foreign.t option; [@option] [@drop_default]
    thread_id : string option; [@key "threadId"] [@option] [@drop_default]
  }
  [@@deriving to_json]

end

(** GitHub as the official GitHub MCP server describes it: the same tool names, arguments and answer shapes,
    answered from one demo repository, with the code, history and code search read from the project's own git. *)

let epoch_of iso =
  try
    Scanf.sscanf iso "%4d-%2d-%2dT%2d:%2d:%2d" (fun year month day hour minute second ->
        let y = if month <= 2 then year - 1 else year in
        let era = (if y >= 0 then y else y - 399) / 400 in
        let yoe = y - (era * 400) in
        let doy = ((153 * (month + if month > 2 then -3 else 9)) + 2) / 5 + day - 1 in
        let doe = (yoe * 365) + (yoe / 4) - (yoe / 100) + doy in
        let days = (era * 146097) + doe - 719468 in
        (days * 86400) + (hour * 3600) + (minute * 60) + second)
  with Scanf.Scan_failure _ | End_of_file | Failure _ -> 0

let iso_of seconds =
  let t = Unix.gmtime (float_of_int seconds) in
  Printf.sprintf "%04d-%02d-%02dT%02d:%02d:%02dZ" (t.tm_year + 1900) (t.tm_mon + 1) t.tm_mday t.tm_hour t.tm_min t.tm_sec

let tools ~root (world : World.Github.t) =
  let open World.Github in
  let world =
    match Sys.getenv_opt "GITHUB_PERSONAL_ACCESS_TOKEN" with
    | Some token when String.starts_with ~prefix:"demo_" token && String.length token > 5 -> { world with me = String.sub token 5 (String.length token - 5) }
    | Some _ | None -> world
  in
  let full_name = world.repository in
  let owner_name, repo_name =
    match String.index_opt full_name '/' with
    | Some slash -> (String.sub full_name 0 slash, String.sub full_name (slash + 1) (String.length full_name - slash - 1))
    | None -> (full_name, full_name)
  in
  let site = "https://github.com/" ^ full_name and api = "https://api.github.com/repos/" ^ full_name in
  let now () = iso_of (int_of_float (Unix.time ())) in
  let fresh = ref 5000 in
  let next () =
    incr fresh;
    !fresh
  in
  let issues = ref world.issues and pulls = ref world.pulls and runs = ref world.runs and jobs = ref world.jobs in
  let releases = ref world.releases and notifications = ref world.notifications and discussions = ref world.discussions in
  let cards = ref world.project.cards and commits = ref world.commits and branches = ref world.branches in
  let pending : (int, string * (int * string * int * side * string) list) Hashtbl.t = Hashtbl.create 4 in
  let attempts : (int, int) Hashtbl.t = Hashtbl.create 4 in
  let failure code id text = { Tool.code; id; text } in
  let missing what id = failure "not_found" id ("Not Found: " ^ what) in
  let strings_of arguments key =
    match By_fields.field arguments key with Some (`List items) -> Some (List.filter_map (function `String text -> Some text | _ -> None) items) | _ -> None
  in
  let number_of arguments key =
    match By_fields.field arguments key with
    | Some (`Int n) -> Some n
    | Some (`Float f) -> Some (int_of_float f)
    | Some (`String s) -> int_of_string_opt s
    | _ -> None
  in
  let required_number arguments key = Option.to_result ~none:(failure "missing_argument" (Tool.Named key) ("Missing argument " ^ key)) (number_of arguments key) in
  let repository arguments =
    match (By_fields.text arguments "owner", By_fields.text arguments "repo") with
    | Some owner, Some repo when String.lowercase_ascii owner = String.lowercase_ascii owner_name && String.lowercase_ascii repo = String.lowercase_ascii repo_name -> Ok ()
    | Some owner, Some repo -> Error (missing "repository" (Tool.Named (owner ^ "/" ^ repo)))
    | None, _ -> Error (failure "missing_argument" (Tool.Named "owner") "Missing argument owner")
    | _, None -> Error (failure "missing_argument" (Tool.Named "repo") "Missing argument repo")
  in
  let ( let* ) = Result.bind in
  let strings items = `List (List.map (fun item -> `String item) items) in
  let opt f = Option.fold ~none:`Null ~some:f in
  let user ?details login =
    (Wire.user_to_json {
        login = login;
        type_ = (if String.ends_with ~suffix:"[bot]" login || login = "Copilot" then "Bot" else "User");
        id = (Hashtbl.hash login mod 9_000_000);
        profile_url = ("https://github.com/" ^ login);
        avatar_url = ("https://avatars.githubusercontent.com/" ^ login);
        details;
      } :> Yojson.Safe.t)
  in
  let repo_ref = (Wire.repo_ref_to_json {
      id = 41_000_017;
      name = repo_name;
      full_name = full_name;
      private_ = false;
      html_url = site;
    } :> Yojson.Safe.t) in
  let association login = if List.mem_assoc login world.collaborators then (if login = owner_name then "OWNER" else "MEMBER") else "NONE" in
  let comment_json kind number (c : comment) =
    (Wire.issue_comment_to_json {
        id = c.id;
        body = c.body;
        html_url = (Printf.sprintf "%s/%s/%d#issuecomment-%d" site kind number c.id);
        user = Derived.Foreign.taken (user c.author);
        author_association = (association c.author);
        created_at = c.at;
        updated_at = c.at;
      } :> Yojson.Safe.t)
  in
  let job_progress (job : job) =
    if List.exists (fun (s : step) -> s.progress = In_progress) job.steps then In_progress
    else if List.for_all (fun (s : step) -> s.progress = Queued) job.steps then Queued
    else if List.exists (fun (s : step) -> s.progress = Completed Failure) job.steps then Completed Failure
    else if List.exists (fun (s : step) -> s.progress = Completed Cancelled) job.steps then Completed Cancelled
    else if List.exists (fun (s : step) -> s.progress = Queued) job.steps then In_progress
    else Completed Success
  in
  let status_of = function
    | Queued -> (`String "queued", `Null)
    | In_progress -> (`String "in_progress", `Null)
    | Completed conclusion ->
        ( `String "completed",
          `String (match conclusion with Success -> "success" | Failure -> "failure" | Cancelled -> "cancelled" | Skipped -> "skipped") )
  in
  let latest_run (p : pull) = List.find_opt (fun (r : run) -> r.pull = Some p.number || (r.branch = p.head && r.pull = None)) !runs in
  let checks (p : pull) = Option.fold ~none:`None ~some:(fun (r : run) -> match r.progress with Completed Success -> `Passed | Completed _ -> `Failed | _ -> `Pending) (latest_run p) in
  let verdicts (p : pull) =
    List.fold_left (fun acc (r : review) -> (r.reviewer, r.verdict) :: List.remove_assoc r.reviewer acc) [] p.reviews
  in
  let approvals p = List.length (List.filter (fun (_, v) -> v = Approved) (verdicts p)) in
  let blocked_by_changes p = List.exists (fun (_, v) -> v = Changes_requested) (verdicts p) in
  let mergeable (p : pull) =
    match p.state with
    | Draft -> "draft"
    | Merged _ | Shut _ -> "unknown"
    | Ready -> if checks p = `Passed && approvals p >= 2 && not (blocked_by_changes p) then "clean" else "blocked"
  in
  let counted patch =
    List.fold_left
      (fun (plus, minus) line ->
        if String.starts_with ~prefix:"@@" line then (plus, minus)
        else if String.starts_with ~prefix:"+" line then (plus + 1, minus)
        else if String.starts_with ~prefix:"-" line then (plus, minus + 1)
        else (plus, minus))
      (0, 0) (String.split_on_char '\n' patch)
  in
  let pull_state (p : pull) = match p.state with Draft | Ready -> "open" | Merged _ | Shut _ -> "closed" in
  let issue_info (i : issue) : Wire.issue =
    let state, state_reason, closed_at, closed_by =
      match i.state with
      | Open -> ("open", None, None, None)
      | Closed { by; at; reason } ->
          ("closed", Some (match reason with Completed -> "completed" | Not_planned -> "not_planned"), Some at, Some by)
    in
    {
      number = i.number;
      title = i.title;
      body = i.body;
      state;
      state_reason;
      closed_at;
      closed_by;
      draft = None;
      html_url = Printf.sprintf "%s/issues/%d" site i.number;
      user = Derived.Foreign.taken (user i.author);
      author_association = Some (association i.author);
      labels = i.labels;
      assignees = i.assignees;
      milestone = i.milestone;
      comments = List.length i.comments;
      created_at = i.created;
      updated_at = List.fold_left (fun _ (c : comment) -> c.at) i.created i.comments;
      has_parent = None;
      has_children = None;
      closed_by_pull_requests = None;
    }
  in
  let issue_json i = (Wire.issue_to_json (issue_info i) :> Yojson.Safe.t) in
  let pull_info (p : pull) : Wire.pull =
    let additions, deletions = List.fold_left (fun (a, d) (f : file) -> let p, m = counted f.patch in (a + p, d + m)) (0, 0) p.files in
    let branch ref_ sha : Wire.branch_ref = { ref_; sha; repo = { full_name; description = world.description } } in
    let head_sha = Option.fold ~none:(sha p.head) ~some:(fun (c : commit) -> c.sha) (List.nth_opt (List.rev p.commits) 0) in
    let merged, merged_by, merged_at, closed_at =
      match p.state with
      | Merged { by; at } -> (true, Some by, Some at, Some at)
      | Shut at -> (false, None, None, Some at)
      | Draft | Ready -> (false, None, None, None)
    in
    {
      number = p.number;
      title = p.title;
      body = p.body;
      state = pull_state p;
      draft = (p.state = Draft);
      merged;
      mergeable_state = mergeable p;
      html_url = Printf.sprintf "%s/pull/%d" site p.number;
      user = Derived.Foreign.taken (user p.author);
      labels = p.labels;
      assignees = p.assignees;
      requested_reviewers = p.requested;
      head = branch p.head head_sha;
      base = branch p.base (sha p.base);
      additions;
      deletions;
      changed_files = List.length p.files;
      commits = List.length p.commits;
      comments = List.length p.comments;
      created_at = p.created;
      updated_at = List.fold_left (fun _ (c : comment) -> c.at) p.created p.comments;
      milestone = p.milestone;
      merged_by;
      merged_at;
      closed_at;
    }
  in
  let pull_json p = (Wire.pull_to_json (pull_info p) :> Yojson.Safe.t) in
  let pull_as_issue p =
    let p = pull_info p in
    (Wire.issue_to_json
       {
         number = p.number; title = p.title; body = p.body; state = p.state; state_reason = None;
         closed_at = p.closed_at; closed_by = None; draft = Some p.draft; html_url = p.html_url; user = p.user; author_association = None;
         labels = p.labels; assignees = p.assignees; milestone = p.milestone; comments = p.comments; created_at = p.created_at; updated_at = p.updated_at;
         has_parent = None; has_children = None; closed_by_pull_requests = None;
       }
      :> Yojson.Safe.t)
  in
  let find_issue n = List.find_opt (fun (i : issue) -> i.number = n) !issues in
  let find_pull n = List.find_opt (fun (p : pull) -> p.number = n) !pulls in
  let pull_of arguments =
    let* n = required_number arguments "pullNumber" in
    Option.to_result ~none:(missing "pull request" (Tool.Numbered n)) (find_pull n)
  in
  let replace_issue (i : issue) = issues := List.map (fun (x : issue) -> if x.number = i.number then i else x) !issues in
  let replace_pull (p : pull) = pulls := List.map (fun (x : pull) -> if x.number = p.number then p else x) !pulls in
  let git arguments =
    match Git.run root arguments with Ok text -> Some text | Error _ -> None
  in
  let resolved reference =
    let candidates =
      match reference with
      | None -> [ "HEAD" ]
      | Some given ->
          let bare =
            List.fold_left
              (fun text prefix -> if String.starts_with ~prefix text then String.sub text (String.length prefix) (String.length text - String.length prefix) else text)
              given [ "refs/heads/"; "refs/tags/" ]
          in
          [ bare; "HEAD" ]
    in
    Option.value ~default:"HEAD" (List.find_opt (fun candidate -> Option.is_some (git [ "rev-parse"; "--verify"; "--quiet"; candidate ^ "^{commit}" ])) candidates)
  in
  let world_branch reference =
    Option.map
      (fun given -> List.fold_left (fun text prefix -> if String.starts_with ~prefix text then String.sub text (String.length prefix) (String.length text - String.length prefix) else text) given [ "refs/heads/"; "refs/tags/" ])
      reference
  in
  let entry_json kind path sha size =
    let name = Filename.basename path in
    (Wire.tree_entry_to_json {
        type_ = kind;
        name = name;
        path = path;
        sha = sha;
        size = size;
        html_url = (Printf.sprintf "%s/%s/%s/%s" site (if kind = "dir" then "tree" else "blob") world.default_branch path);
      } :> Yojson.Safe.t)
  in
  let tree_entries reference path recursive =
    Option.map
      (fun output ->
        List.filter_map
          (fun line ->
            match String.index_opt line '\t' with
            | None -> None
            | Some tab -> (
                let meta = String.split_on_char ' ' (String.sub line 0 tab) |> List.filter (fun part -> part <> "") in
                let file = String.sub line (tab + 1) (String.length line - tab - 1) in
                match meta with
                | [ mode; kind; sha; size ] -> Some (mode, kind, sha, int_of_string_opt (String.trim size), file)
                | _ -> None))
          (String.split_on_char '\n' output))
      (git
         ([ "ls-tree"; "-l" ]
         @ (if recursive then [ "-r"; "-t" ] else [])
         @ [ resolved reference ]
         @ match path with "" -> [] | dir -> [ "--"; (if String.ends_with ~suffix:"/" dir then dir else dir ^ "/") ]))
  in
  let commit_json ?files (c : commit) =
    let who = (Wire.commit_identity_to_json {
        name = c.author;
        email = (c.author ^ "@users.noreply.github.com");
        date = c.date;
      } :> Yojson.Safe.t) in
    (Wire.commit_to_json {
        sha = c.sha;
        html_url = (site ^ "/commit/" ^ c.sha);
        commit = {
          message = c.message;
          author = Derived.Foreign.taken (who);
          committer = Derived.Foreign.taken (who);
        };
        author = Derived.Foreign.taken (if List.mem_assoc c.author world.collaborators then user c.author else `Null);
        committer = Derived.Foreign.taken (if List.mem_assoc c.author world.collaborators then user c.author else `Null);
        files;
      } :> Yojson.Safe.t)
  in
  let local_commits path limit =
    Option.fold ~none:[]
      ~some:(fun output ->
        List.filter_map
          (fun line ->
            match String.split_on_char '\x1f' line with
            | [ sha; author; date; subject ] -> Some { sha; message = subject; author; date; files = Option.to_list path }
            | _ -> None)
          (String.split_on_char '\n' output))
      (git ([ "log"; "-n"; string_of_int limit; "--format=%H%x1f%an%x1f%aI%x1f%s" ] @ Option.fold ~none:[] ~some:(fun p -> [ "--"; p ]) path))
  in
  let run_by id = List.find_opt (fun (r : run) -> r.id = id) !runs in
  let workflow_of (r : run) = List.find_opt (fun (w : workflow) -> w.id = r.workflow) world.workflows in
  let job_times (job : job) =
    let start = Option.fold ~none:0 ~some:(fun (r : run) -> epoch_of r.started) (run_by job.run) + 4 in
    List.rev
      (snd
         (List.fold_left
            (fun (at, acc) (s : step) -> (at + s.seconds, (s, at, at + s.seconds) :: acc))
            (start, []) job.steps))
  in
  let job_info (job : job) : Wire.job =
    let status, conclusion = status_of (job_progress job) in
    let timed = job_times job in
    let r = run_by job.run in
    let first = Option.fold ~none:0 ~some:(fun (_, at, _) -> at) (List.nth_opt timed 0) in
    let last = List.fold_left (fun _ (_, _, finish) -> finish) first timed in
    {
        id = job.id;
        run_id = job.run;
        name = job.name;
        workflow_name = Derived.Foreign.taken (opt (fun (w : workflow) -> `String w.name) (Option.bind r workflow_of));
        status = Derived.Foreign.taken (status);
        conclusion = Derived.Foreign.taken (conclusion);
        head_branch = Derived.Foreign.taken (opt (fun (r : run) -> `String r.branch) r);
        head_sha = Derived.Foreign.taken (opt (fun (r : run) -> `String r.sha) r);
        html_url = (Printf.sprintf "%s/actions/runs/%d/job/%d" site job.run job.id);
        run_attempt = (Option.value ~default:1 (Hashtbl.find_opt attempts job.run));
        runner_name = "GitHub Actions 12";
        labels = Derived.Foreign.taken (strings [ "ubuntu-latest" ]);
        steps = Derived.Foreign.taken (`List
            (List.mapi
               (fun index ((s : step), at, finish) ->
                 let status, conclusion = status_of s.progress in
                 let started_at, completed_at =
                   match s.progress with
                   | Queued -> (None, None)
                   | In_progress -> (Some (iso_of at), None)
                   | Completed _ -> (Some (iso_of at), Some (iso_of finish))
                 in
                 (Wire.job_step_to_json
                    { name = s.name; status = Derived.Foreign.taken status; conclusion = Derived.Foreign.taken conclusion; number = index + 1; started_at; completed_at }
                   :> Yojson.Safe.t))
               timed));
        created_at = Derived.Foreign.taken (opt (fun (r : run) -> `String r.started) r);
        started_at = (iso_of first);
        completed_at = Derived.Foreign.taken (match job_progress job with Completed _ -> `String (iso_of last) | _ -> `Null);
      }
  in
  let job_json job = (Wire.job_to_json (job_info job) :> Yojson.Safe.t) in
  let run_json (r : run) =
    let status, conclusion = status_of r.progress in
    let w = workflow_of r in
    let duration = List.fold_left (fun total (job : job) -> if job.run = r.id then max total (List.fold_left (fun t (s : step) -> t + s.seconds) 0 job.steps) else total) 0 !jobs in
    (Wire.run_to_json {
        id = r.id;
        name = Derived.Foreign.taken (opt (fun (w : workflow) -> `String w.name) w);
        display_title = r.title;
        workflow_id = r.workflow;
        run_number = r.number;
        run_attempt = (Option.value ~default:1 (Hashtbl.find_opt attempts r.id));
        event = r.event;
        status = Derived.Foreign.taken (status);
        conclusion = Derived.Foreign.taken (conclusion);
        head_branch = r.branch;
        head_sha = r.sha;
        head_commit = {
          message = r.title;
        };
        path = Derived.Foreign.taken (opt (fun (w : workflow) -> `String w.path) w);
        html_url = (Printf.sprintf "%s/actions/runs/%d" site r.id);
        pull_requests = Derived.Foreign.taken (`List (List.map (fun n -> `Int n) (Option.to_list r.pull)));
        actor = Derived.Foreign.taken (user r.actor);
        triggering_actor = Derived.Foreign.taken (user r.actor);
        created_at = r.started;
        updated_at = (iso_of (epoch_of r.started + duration + 8));
        run_started_at = r.started;
      } :> Yojson.Safe.t)
  in
  let log_of (job : job) =
    String.concat "\n"
      (List.concat_map
         (fun ((s : step), at, finish) ->
           match s.progress with
           | Queued -> []
           | _ ->
               let stamp offset = iso_of offset |> fun text -> String.sub text 0 19 ^ ".0000000Z " in
               let body = match s.output with [] -> [ (if s.name = "Set up job" then "Current runner version: '2.320.0'" else s.name) ] | lines -> lines in
               ((stamp at ^ "##[group]" ^ s.name) :: List.mapi (fun i line -> stamp (min finish (at + i + 1)) ^ line) body) @ [ stamp finish ^ "##[endgroup]" ])
         (job_times job))
  in
  let terms query =
    let rec go acc current quoted = function
      | [] -> List.rev (if current = "" then acc else current :: acc)
      | '"' :: rest -> go acc current (not quoted) rest
      | ' ' :: rest when not quoted -> go (if current = "" then acc else current :: acc) "" quoted rest
      | c :: rest -> go acc (current ^ String.make 1 c) quoted rest
    in
    go [] "" false (List.init (String.length query) (String.get query))
  in
  let qualifier term =
    match String.index_opt term ':' with
    | Some colon when colon > 0 -> Some (String.lowercase_ascii (String.sub term 0 colon), String.sub term (colon + 1) (String.length term - colon - 1))
    | _ -> None
  in
  let contains text fragment =
    let text = String.lowercase_ascii text and fragment = String.lowercase_ascii fragment in
    let n = String.length fragment in
    let rec at i = i + n <= String.length text && (String.sub text i n = fragment || at (i + 1)) in
    n = 0 || at 0
  in
  let issue_matches query (i : issue) =
    List.for_all
      (fun term ->
        match qualifier term with
        | Some ("is", "open") | Some ("state", "open") -> i.state = Open
        | Some ("is", "closed") | Some ("state", "closed") -> i.state <> Open
        | Some ("is", ("issue" | "public")) | Some (("repo" | "org" | "user" | "sort" | "in" | "archived"), _) -> true
        | Some ("is", _) -> false
        | Some ("label", l) -> List.exists (fun x -> String.lowercase_ascii x = String.lowercase_ascii l) i.labels
        | Some ("assignee", a) -> List.mem a i.assignees || (a = "@me" && List.mem world.me i.assignees)
        | Some ("author", a) -> i.author = a || (a = "@me" && i.author = world.me)
        | Some ("milestone", m) -> i.milestone = Some m
        | Some ("no", "assignee") -> i.assignees = []
        | Some ("no", "milestone") -> i.milestone = None
        | Some ("no", "label") -> i.labels = []
        | Some (("mentions" | "involves"), who) -> List.exists (fun (c : comment) -> contains c.body ("@" ^ who)) i.comments || i.author = who || List.mem who i.assignees
        | Some _ -> contains (i.title ^ " " ^ i.body) term
        | None -> contains (i.title ^ " " ^ i.body ^ " #" ^ string_of_int i.number) term)
      (terms query)
  in
  let pull_matches query (p : pull) =
    List.for_all
      (fun term ->
        match qualifier term with
        | Some ("is", "open") | Some ("state", "open") -> pull_state p = "open"
        | Some ("is", "closed") | Some ("state", "closed") -> pull_state p = "closed"
        | Some ("is", "merged") -> (match p.state with Merged _ -> true | _ -> false)
        | Some ("is", "unmerged") -> (match p.state with Merged _ -> false | _ -> true)
        | Some ("is", "draft") -> p.state = Draft
        | Some ("draft", "true") -> p.state = Draft
        | Some ("draft", "false") -> p.state <> Draft
        | Some ("is", ("pr" | "public")) | Some (("type" | "repo" | "org" | "user" | "sort" | "in" | "archived"), _) -> true
        | Some ("is", _) -> false
        | Some ("review", "approved") -> approvals p >= 1 && not (blocked_by_changes p)
        | Some ("review", "changes_requested") -> blocked_by_changes p
        | Some ("review", "required") -> p.state = Ready && approvals p < 2 && not (blocked_by_changes p)
        | Some ("review", "none") -> p.reviews = []
        | Some ("status", "success") -> checks p = `Passed
        | Some ("status", "failure") -> checks p = `Failed
        | Some ("status", "pending") -> checks p = `Pending
        | Some ("review-requested", who) -> List.mem who p.requested || (who = "@me" && List.mem world.me p.requested)
        | Some ("reviewed-by", who) -> List.exists (fun (r : review) -> r.reviewer = who) p.reviews
        | Some ("label", l) -> List.exists (fun x -> String.lowercase_ascii x = String.lowercase_ascii l) p.labels
        | Some ("assignee", a) -> List.mem a p.assignees || (a = "@me" && List.mem world.me p.assignees)
        | Some ("author", a) -> p.author = a || (a = "@me" && p.author = world.me)
        | Some ("head", h) -> p.head = h
        | Some ("base", b) -> p.base = b
        | Some ("milestone", m) -> p.milestone = Some m
        | Some ("involves", who) -> p.author = who || List.mem who p.assignees || List.mem who p.requested
        | Some _ -> contains (p.title ^ " " ^ p.body) term
        | None -> contains (p.title ^ " " ^ p.body ^ " #" ^ string_of_int p.number) term)
      (terms query)
  in
  let search_result items = (Wire.search_results_to_json {
      total_count = (List.length items);
      incomplete_results = false;
      items = Derived.Foreign.taken (`List items);
    } :> Yojson.Safe.t) in
  let page arguments items =
    let size = Option.value ~default:30 (number_of arguments "perPage") and at = Option.value ~default:1 (number_of arguments "page") in
    List.filteri (fun index _ -> index >= (at - 1) * size && index < at * size) items
  in
  let thread_id (t : thread) = Option.fold ~none:"PRRT_kwDO0" ~some:(fun (c : comment) -> "PRRT_kwDO" ^ string_of_int c.id) (List.nth_opt t.replies 0) in
  let thread_json (p : pull) (t : thread) =
    (Wire.review_thread_to_json {
        id = (thread_id t);
        is_resolved = (t.resolution = Resolved);
        is_outdated = false;
        is_collapsed = (t.resolution = Resolved);
        comments = Derived.Foreign.taken (`List
            (List.map
               (fun (c : comment) ->
                 (Wire.thread_comment_to_json {
                     body = c.body;
                     path = t.path;
                     line = t.line;
                     original_line = t.line;
                     side = (match t.side with Left -> "LEFT" | Right -> "RIGHT");
                     author = c.author;
                     created_at = c.at;
                     updated_at = c.at;
                     html_url = (Printf.sprintf "%s/pull/%d#discussion_r%d" site p.number c.id);
                   } :> Yojson.Safe.t))
               t.replies));
        total_count = (List.length t.replies);
      } :> Yojson.Safe.t)
  in
  let review_json (p : pull) index (r : review) =
    (Wire.pull_review_to_json {
        id = ((p.number * 1000) + index + 1);
        state = (match r.verdict with Approved -> "APPROVED" | Changes_requested -> "CHANGES_REQUESTED" | Commented -> "COMMENTED");
        body = r.body;
        html_url = (Printf.sprintf "%s/pull/%d#pullrequestreview-%d" site p.number ((p.number * 1000) + index + 1));
        user = Derived.Foreign.taken (user r.reviewer);
        commit_id = (Option.fold ~none:"" ~some:(fun (c : commit) -> c.sha) (List.nth_opt (List.rev p.commits) 0));
        submitted_at = r.at;
        author_association = (association r.reviewer);
      } :> Yojson.Safe.t)
  in
  let diff_of (p : pull) =
    String.concat "\n"
      (List.concat_map
         (fun (f : file) ->
           let source = match f.change with Renamed old -> old | _ -> f.path in
           [ Printf.sprintf "diff --git a/%s b/%s" source f.path ]
           @ (match f.change with Added -> [ "new file mode 100644"; "--- /dev/null" ] | Removed -> [ "deleted file mode 100644"; "--- a/" ^ source ] | _ -> [ "--- a/" ^ source ])
           @ [ (match f.change with Removed -> "+++ /dev/null" | _ -> "+++ b/" ^ f.path); f.patch ])
         p.files)
    ^ "\n"
  in
  let check_runs (p : pull) =
    Option.fold ~none:[]
      ~some:(fun (r : run) ->
        List.filter_map
          (fun (job : job) ->
            if job.run <> r.id then None
            else
              let info = job_info job in
              Some
                (Wire.check_result_to_json
                   {
                     id = info.id; name = info.name; status = info.status; conclusion = info.conclusion; html_url = info.html_url;
                     started_at = info.started_at; completed_at = info.completed_at;
                     details_url = Printf.sprintf "%s/actions/runs/%d/job/%d" site r.id job.id;
                     app = { slug = "github-actions"; name = "GitHub Actions" };
                   }
                  :> Yojson.Safe.t))
          !jobs)
      (latest_run p)
    @ List.filter_map
        (fun (check : check) ->
          if check.pull <> p.number then None
          else
            Some
              (Wire.check_run_to_json {
                  id = (Hashtbl.hash (check.pull, check.name) mod 9_000_000);
                  name = check.name;
                  status = "completed";
                  conclusion = (match check.conclusion with Success -> "success" | Failure -> "failure" | Cancelled -> "cancelled" | Skipped -> "skipped");
                  html_url = (Printf.sprintf "%s/pull/%d/checks" site p.number);
                  started_at = p.created;
                  completed_at = p.created;
                  app = {
                    slug = check.app;
                    name = check.app;
                  };
                } :> Yojson.Safe.t))
        world.checks
  in
  let respond ?state ?user ?thread_id message =
    (Wire.response_to_json { message; state; user = Option.map Derived.Foreign.taken user; thread_id } :> Yojson.Safe.t)
  in
  let rerun ~only_failed (r : run) =
    Hashtbl.replace attempts r.id (1 + Option.value ~default:1 (Hashtbl.find_opt attempts r.id));
    runs := List.map (fun (x : run) -> if x.id = r.id then { x with progress = Queued; started = now () } else x) !runs;
    jobs :=
      List.map
        (fun (job : job) ->
          if job.run = r.id && ((not only_failed) || match job_progress job with Completed (Failure | Cancelled) -> true | _ -> false) then
            { job with steps = List.map (fun (s : step) -> { s with progress = Queued; seconds = 0; output = [] }) job.steps }
          else job)
        !jobs
  in
  let notification_json (n : notification) =
    let kind, url =
      match n.subject with
      | Issue number -> ("Issue", `String (Printf.sprintf "%s/issues/%d" api number))
      | Pull number -> ("PullRequest", `String (Printf.sprintf "%s/pulls/%d" api number))
      | Run id -> ("CheckSuite", `String (Printf.sprintf "%s/actions/runs/%d" api id))
      | Tagged tag -> ("Release", `String (Printf.sprintf "%s/releases/tags/%s" api tag))
      | Discussion number -> ("Discussion", `String (Printf.sprintf "%s/discussions/%d" api number))
    in
    (Wire.notification_to_json {
        id = n.thread;
        repository = Derived.Foreign.taken (repo_ref);
        subject = {
          title = n.title;
          type_ = kind;
          url = Derived.Foreign.taken (url);
        };
        reason = n.reason;
        unread = (n.unread = `Unread);
        updated_at = n.updated;
        last_read_at = Derived.Foreign.taken (match n.unread with `Read -> `String n.updated | `Unread -> `Null);
      } :> Yojson.Safe.t)
  in
  let release_json (r : release) =
    (Wire.release_to_json
       {
         id = r.id;
         tag_name = r.tag;
         name = r.name;
         body = r.body;
         html_url = site ^ "/releases/tag/" ^ r.tag;
         prerelease = (match r.publication with Prerelease _ -> true | _ -> false);
         draft = (r.publication = Unpublished);
         author = Derived.Foreign.taken (user r.author);
         published_at = (match r.publication with Unpublished -> None | Prerelease at | Published at -> Some at);
       }
      :> Yojson.Safe.t)
  in
  let subject_content = function
    | Issue n ->
        Option.map
          (fun (i : issue) ->
            let content : Wire.subject =
              { number = i.number; title = i.title; state = (if i.state = Open then "OPEN" else "CLOSED");
                html_url = Printf.sprintf "%s/issues/%d" site i.number; repository = full_name; author = i.author;
                assignees = i.assignees; labels = i.labels; draft = None }
            in
            ("Issue", content))
          (find_issue n)
    | Pull n ->
        Option.map
          (fun (p : pull) ->
            let content : Wire.subject =
              { number = p.number; title = p.title; state = (match p.state with Merged _ -> "MERGED" | Shut _ -> "CLOSED" | Draft | Ready -> "OPEN");
                html_url = Printf.sprintf "%s/pull/%d" site p.number; repository = full_name; author = p.author;
                assignees = p.assignees; labels = p.labels; draft = Some (p.state = Draft) }
            in
            ("PullRequest", content))
          (find_pull n)
    | Run _ | Tagged _ | Discussion _ -> None
  in
  let option_json name = (Wire.field_option_to_json {
      id = (String.sub (Digest.to_hex (Digest.string name)) 0 8);
      name = name;
      color = "GRAY";
    } :> Yojson.Safe.t) in
  let card_json (c : card) =
    Option.map
      (fun (kind, content) ->
        (Wire.project_card_to_json {
            id = c.item;
            node_id = ("PVTI_lADO" ^ string_of_int c.item);
            content_type = kind;
            content = Derived.Foreign.of_json (Wire.subject_to_json content);
            fields = Derived.Foreign.taken (`List
                [
                  (Wire.card_title_field_to_json {
                      id = 101;
                      name = "Title";
                      data_type = "title";
                      value = content.title;
                    } :> Yojson.Safe.t);
                  (Wire.card_select_field_to_json {
                      id = 102;
                      name = "Status";
                      data_type = "single_select";
                      value = Derived.Foreign.taken (option_json c.status);
                    } :> Yojson.Safe.t);
                  (Wire.card_select_field_to_json {
                      id = 103;
                      name = "Priority";
                      data_type = "single_select";
                      value = Derived.Foreign.taken (option_json c.priority);
                    } :> Yojson.Safe.t);
                ]);
          } :> Yojson.Safe.t))
      (subject_content c.content)
  in
  let new_comment author body = { id = next () * 100; author; at = now (); body } in
  let open By_fields in
  [
    {
      name = "get_me";
      about = "Get details of the authenticated GitHub user.";
      access = Reads;
      fields = [];
      run = (fun _ -> Ok (user ~details:{ name = String.capitalize_ascii world.me; company = owner_name } world.me));
    };
    {
      name = "search_repositories";
      about = "Find GitHub repositories by name, description, readme, topics or other metadata.";
      access = Reads;
      fields =
        [
          required "query" `String "Repository search query, e.g. 'repo:owner/name' or 'topic:react'";
          optional "sort" `String "Sort field"; optional "order" `String "Sort order"; optional "page" `Integer "Page number";
          optional "perPage" `Integer "Results per page"; optional "minimal_output" `Boolean "Return minimal repository information";
        ];
      run =
        (fun arguments ->
          let* query = given arguments "query" in
          let matches =
            List.for_all
              (fun term ->
                match qualifier term with
                | Some ("repo", wanted) ->
                    let wanted = String.lowercase_ascii wanted in
                    wanted = String.lowercase_ascii full_name || String.ends_with ~suffix:("/" ^ String.lowercase_ascii repo_name) wanted
                | Some (("user" | "org"), who) -> String.lowercase_ascii who = String.lowercase_ascii owner_name || List.mem_assoc who world.collaborators
                | Some ("topic", topic) -> List.mem topic world.topics
                | Some _ -> true
                | None -> contains (full_name ^ " " ^ world.description ^ " " ^ String.concat " " world.topics) term)
              (terms query)
          in
          Ok
            (search_result
               (if matches then
                  [
                    (Wire.repository_to_json {
                        id = 41_000_017;
                        name = repo_name;
                        full_name = full_name;
                        description = world.description;
                        html_url = site;
                        homepage = world.homepage;
                        language = "TypeScript";
                        stargazers_count = world.stars;
                        forks_count = world.forks;
                        subscribers_count = world.watchers;
                        watchers_count = world.stars;
                        open_issues_count = (List.length (List.filter (fun (i : issue) -> i.state = Open) !issues) + List.length (List.filter (fun p -> pull_state p = "open") !pulls));
                        updated_at = (Option.fold ~none:"" ~some:(fun (c : commit) -> c.date) (List.nth_opt !commits 0));
                        created_at = "2023-01-18T10:00:00Z";
                        topics = Derived.Foreign.taken (strings world.topics);
                        private_ = false;
                        fork = true;
                        archived = false;
                        default_branch = world.default_branch;
                      } :> Yojson.Safe.t);
                  ]
                else [])));
    };
    {
      name = "get_file_contents";
      about = "Get the contents of a file or directory from a GitHub repository.";
      access = Reads;
      fields =
        [
          required "owner" `String "Repository owner"; required "repo" `String "Repository name"; optional "path" `String "Path to file/directory";
          optional "ref" `String "Accepts optional git refs such as refs/tags/{tag}, refs/heads/{branch} or refs/pull/{pr_number}/head"; optional "sha" `String "Accepts optional commit SHA";
        ];
      run =
        (fun arguments ->
          let* () = repository arguments in
          let path = Option.value ~default:"" (text arguments "path") |> fun p -> if String.starts_with ~prefix:"/" p then String.sub p 1 (String.length p - 1) else p in
          let reference = match text arguments "sha" with Some _ as given -> given | None -> text arguments "ref" in
          let commit = resolved reference in
          match (path, git [ "cat-file"; "-t"; commit ^ ":" ^ path ]) with
          | _, Some kind when String.trim kind = "blob" ->
              let content = Option.value ~default:"" (git [ "show"; commit ^ ":" ^ path ]) in
              let blob = String.trim (Option.value ~default:"" (git [ "rev-parse"; commit ^ ":" ^ path ])) in
              Ok
                (Wire.file_content_to_json {
                    text = (Printf.sprintf "successfully downloaded text file (SHA: %s)" blob);
                    resources = Derived.Foreign.taken (`List
                         [
                           (Wire.file_resource_to_json {
                               uri = (Printf.sprintf "repo://%s/%s/refs/heads/%s/contents/%s" owner_name repo_name (Option.value ~default:world.default_branch (world_branch reference)) path);
                               mime_type = "text/plain; charset=utf-8";
                               text = content;
                             } :> Yojson.Safe.t);
                         ]);
                  } :> Yojson.Safe.t)
          | _, (Some _ | None) when path = "" || Option.is_some (git [ "cat-file"; "-t"; commit ^ ":" ^ path ]) ->
              Ok
                (`List
                   (List.map
                      (fun (_, kind, sha, size, file) -> entry_json (if kind = "tree" then "dir" else "file") file sha (Option.value ~default:0 size))
                      (Option.value ~default:[] (tree_entries reference path false))))
          | _ -> Error (missing "file" (Tool.Named path)));
    };
    {
      name = "get_repository_tree";
      about = "Get the tree structure (files and directories) of a GitHub repository at a specific ref or SHA.";
      access = Reads;
      fields =
        [
          required "owner" `String "Repository owner"; required "repo" `String "Repository name";
          optional "tree_sha" `String "The SHA1 value or ref (branch or tag) name of the tree"; optional "recursive" `Boolean "Return the objects or subtrees referenced by the tree";
          optional "path_filter" `String "Optional path prefix to filter the tree results";
        ];
      run =
        (fun arguments ->
          let* () = repository arguments in
          let recursive = flag arguments "recursive" ~set:true ~unset:false in
          let filter = Option.value ~default:"" (text arguments "path_filter") in
          let reference = text arguments "tree_sha" in
          let entries = List.filter (fun (_, _, _, _, file) -> String.starts_with ~prefix:filter file) (Option.value ~default:[] (tree_entries reference "" recursive)) in
          let tree = String.trim (Option.value ~default:"" (git [ "rev-parse"; resolved reference ^ "^{tree}" ])) in
          Ok
            (Wire.tree_to_json {
                sha = tree;
                truncated = false;
                tree = Derived.Foreign.taken (`List
                     (List.map
                        (fun (mode, kind, sha, size, file) ->
                          (Wire.repository_tree_entry_to_json { path = file; kind; mode; sha; url = api ^ "/git/" ^ kind ^ "s/" ^ sha; size } :> Yojson.Safe.t))
                        entries));
                tree_sha = tree;
                owner = owner_name;
                repo = repo_name;
                recursive = recursive;
                count = (List.length entries);
              } :> Yojson.Safe.t));
    };
    {
      name = "list_branches";
      about = "List branches in a GitHub repository.";
      access = Reads;
      fields = [ required "owner" `String "Repository owner"; required "repo" `String "Repository name"; optional "page" `Integer "Page number"; optional "perPage" `Integer "Results per page" ];
      run =
        (fun arguments ->
          let* () = repository arguments in
          Ok (`List (page arguments (List.map (fun (name, sha, protection) -> (Wire.branch_to_json {
              name = name;
              sha = sha;
              protected = (protection = `Protected);
            } :> Yojson.Safe.t)) !branches))));
    };
    {
      name = "list_tags";
      about = "List git tags in a GitHub repository.";
      access = Reads;
      fields = [ required "owner" `String "Repository owner"; required "repo" `String "Repository name"; optional "page" `Integer "Page number"; optional "perPage" `Integer "Results per page" ];
      run = (fun arguments -> let* () = repository arguments in Ok (`List (List.map (fun (name, sha) -> (Wire.tag_to_json {
          name = name;
          sha = sha;
        } :> Yojson.Safe.t)) world.tags)));
    };
    {
      name = "list_commits";
      about = "Get list of commits of a branch in a GitHub repository.";
      access = Reads;
      fields =
        [
          required "owner" `String "Repository owner"; required "repo" `String "Repository name"; optional "sha" `String "Commit SHA, branch or tag name";
          optional "path" `String "Only commits containing this file path"; optional "author" `String "Author username"; optional "page" `Integer "Page number";
          optional "perPage" `Integer "Results per page";
        ];
      run =
        (fun arguments ->
          let* () = repository arguments in
          let path = text arguments "path" in
          let branch = Option.value ~default:world.default_branch (text arguments "sha") in
          let story =
            match List.find_opt (fun (p : pull) -> p.head = branch) !pulls with
            | Some p -> List.rev p.commits @ !commits
            | None -> !commits
          in
          let story = List.filter (fun (c : commit) -> Option.fold ~none:true ~some:(fun p -> List.mem p c.files) path) story in
          let story = List.filter (fun (c : commit) -> Option.fold ~none:true ~some:(fun a -> c.author = a) (text arguments "author")) story in
          let older = match text arguments "author" with Some _ -> [] | None -> local_commits path 30 in
          Ok (`List (page arguments (List.map commit_json (story @ older)))));
    };
    {
      name = "get_commit";
      about = "Get details for a commit from a GitHub repository.";
      access = Reads;
      fields = [ required "owner" `String "Repository owner"; required "repo" `String "Repository name"; required "sha" `String "Commit SHA, branch name, or tag name"; optional "detail" `String "none, stats or patch" ];
      run =
        (fun arguments ->
          let* () = repository arguments in
          let* wanted = given arguments "sha" in
          let all = !commits @ List.concat_map (fun (p : pull) -> p.commits) !pulls in
          match List.find_opt (fun (c : commit) -> c.sha = wanted || String.starts_with ~prefix:wanted c.sha) all with
          | Some c ->
              let files = List.map (fun filename : Wire.commit_file -> { filename; status = "modified" }) c.files in
              Ok (commit_json ~files c)
          | None ->
              Option.to_result ~none:(missing "commit" (Tool.Named wanted))
                (Option.map (fun c -> commit_json ~files:[] c)
                   (List.find_opt (fun (c : commit) -> String.starts_with ~prefix:wanted c.sha) (local_commits None 200))));
    };
    {
      name = "list_releases";
      about = "List releases in a GitHub repository.";
      access = Reads;
      fields = [ required "owner" `String "Repository owner"; required "repo" `String "Repository name"; optional "page" `Integer "Page number"; optional "perPage" `Integer "Results per page" ];
      run = (fun arguments -> let* () = repository arguments in Ok (`List (List.map release_json !releases)));
    };
    {
      name = "get_latest_release";
      about = "Get the latest release in a GitHub repository.";
      access = Reads;
      fields = [ required "owner" `String "Repository owner"; required "repo" `String "Repository name" ];
      run =
        (fun arguments ->
          let* () = repository arguments in
          Option.to_result ~none:(missing "release" (Tool.Named "latest"))
            (Option.map release_json (List.find_opt (fun (r : release) -> match r.publication with Published _ -> true | _ -> false) !releases)));
    };
    {
      name = "get_release_by_tag";
      about = "Get a specific release by its tag name in a GitHub repository.";
      access = Reads;
      fields = [ required "owner" `String "Repository owner"; required "repo" `String "Repository name"; required "tag" `String "Tag name (e.g., 'v1.0.0')" ];
      run =
        (fun arguments ->
          let* () = repository arguments in
          let* tag = given arguments "tag" in
          Option.to_result ~none:(missing "release" (Tool.Named tag)) (Option.map release_json (List.find_opt (fun (r : release) -> r.tag = tag) !releases)));
    };
    {
      name = "list_issues";
      about = "List issues in a GitHub repository. For pagination, use the 'endCursor' from the previous response's 'pageInfo' in the 'after' parameter.";
      access = Reads;
      fields =
        [
          required "owner" `String "Repository owner"; required "repo" `String "Repository name"; optional "state" `String "Filter by state: OPEN or CLOSED";
          optional "labels" `Strings "Filter by labels"; optional "orderBy" `String "Order issues by field"; optional "direction" `String "Order direction";
          optional "since" `String "Filter by date (ISO 8601 timestamp)"; optional "perPage" `Integer "Results per page"; optional "after" `String "Cursor for pagination";
        ];
      run =
        (fun arguments ->
          let* () = repository arguments in
          let state = Option.map String.lowercase_ascii (text arguments "state") in
          let labels = Option.value ~default:[] (strings_of arguments "labels") in
          let kept =
            List.filter
              (fun (i : issue) ->
                (match state with Some "open" -> i.state = Open | Some "closed" -> i.state <> Open | _ -> true)
                && List.for_all (fun l -> List.mem l i.labels) labels)
              !issues
          in
          Ok
            (Wire.issue_page_to_json {
                issues = Derived.Foreign.taken (`List (List.map issue_json kept));
                total_count = (List.length kept);
                page_info = {
                  has_next_page = false;
                  has_previous_page = false;
                  start_cursor = "";
                  end_cursor = "";
                };
              } :> Yojson.Safe.t));
    };
    {
      name = "issue_read";
      about = "Get information about a specific issue in a GitHub repository: get, get_comments, get_sub_issues, get_parent or get_labels.";
      access = Reads;
      fields =
        [
          required "method" (`Choice [ "get"; "get_comments"; "get_sub_issues"; "get_parent"; "get_labels" ]) "The read operation to perform on a single issue";
          required "owner" `String "The owner of the repository"; required "repo" `String "The name of the repository"; required "issue_number" `Integer "The number of the issue";
          optional "page" `Integer "Page number"; optional "perPage" `Integer "Results per page";
        ];
      run =
        (fun arguments ->
          let* () = repository arguments in
          let* meth = given arguments "method" in
          let* n = required_number arguments "issue_number" in
          let as_issue = Option.map (fun i -> `Issue i) (find_issue n) and as_pull = Option.map (fun p -> `Pull p) (find_pull n) in
          let* found = Option.to_result ~none:(missing "issue" (Tool.Numbered n)) (match as_issue with Some _ -> as_issue | None -> as_pull) in
          match (meth, found) with
          | "get", `Issue i ->
              let references = List.filter_map find_pull i.closing in
              let closed_by_pull_requests : Wire.references =
                {
                  total_count = List.length references;
                  references =
                    Derived.Foreign.of_json
                      (list_to_json Wire.issue_reference_to_json
                         (List.map
                            (fun (p : pull) : Wire.issue_reference ->
                              { number = p.number; title = p.title;
                                state = (match p.state with Merged _ -> "MERGED" | Shut _ -> "CLOSED" | Draft | Ready -> "OPEN");
                                url = Printf.sprintf "%s/pull/%d" site p.number; repository = full_name })
                            references));
                }
              in
              Ok
                (Wire.issue_to_json
                   { (issue_info i) with has_parent = Some false; has_children = Some false; closed_by_pull_requests = Some closed_by_pull_requests }
                  :> Yojson.Safe.t)
          | "get", `Pull p -> Ok (pull_as_issue p)
          | "get_comments", `Issue i -> Ok (`List (List.map (comment_json "issues" i.number) i.comments))
          | "get_comments", `Pull p -> Ok (`List (List.map (comment_json "pull" p.number) p.comments))
          | "get_labels", (`Issue { labels; _ } | `Pull { labels; _ }) ->
              Ok
                (Wire.labels_to_json {
                    labels = Derived.Foreign.taken (`List
                         (List.filter_map
                            (fun name ->
                              Option.map
                                (fun (_, color, about) -> (Wire.label_to_json {
                                    name = name;
                                    color = color;
                                    description = about;
                                  } :> Yojson.Safe.t))
                                (List.find_opt (fun (l, _, _) -> l = name) world.labels))
                            labels));
                    total_count = (List.length labels);
                  } :> Yojson.Safe.t)
          | ("get_sub_issues" | "get_parent"), _ -> Ok (`List [])
          | other, _ -> Error (failure "unknown_method" (Tool.Named other) ("Unknown method " ^ other)));
    };
    {
      name = "issue_write";
      about = "Create a new or update an existing issue in a GitHub repository.";
      access = Changes;
      fields =
        [
          required "method" (`Choice [ "create"; "update" ]) "Write operation to perform on a single issue"; required "owner" `String "Repository owner";
          required "repo" `String "Repository name"; optional "issue_number" `Integer "Issue number to update"; optional "title" `String "Issue title";
          optional "body" `String "Issue body content"; optional "labels" `Strings "Labels to apply to this issue"; optional "assignees" `Strings "Usernames to assign to this issue";
          optional "milestone" `Integer "Milestone number"; optional "state" (`Choice [ "open"; "closed" ]) "New state";
          optional "state_reason" (`Choice [ "completed"; "not_planned"; "duplicate" ]) "Reason for the state change";
        ];
      run =
        (fun arguments ->
          let* () = repository arguments in
          let* meth = given arguments "method" in
          let answer number = Ok (Wire.created_issue_to_json {
              id = (string_of_int (number * 7919));
              url = (Printf.sprintf "%s/issues/%d" site number);
              number = number;
            } :> Yojson.Safe.t) in
          match meth with
          | "create" ->
              let* title = given arguments "title" in
              let number = 1 + List.fold_left (fun top (i : issue) -> max top i.number) (List.fold_left (fun top (p : pull) -> max top p.number) 0 !pulls) !issues in
              issues :=
                {
                  number;
                  title;
                  author = world.me;
                  state = Open;
                  labels = Option.value ~default:[] (strings_of arguments "labels");
                  assignees = Option.value ~default:[] (strings_of arguments "assignees");
                  milestone = None;
                  created = now ();
                  body = Option.value ~default:"" (text arguments "body");
                  comments = [];
                  closing = [];
                }
                :: !issues;
              answer number
          | "update" -> (
              let* n = required_number arguments "issue_number" in
              let state_of (current : issue_state) =
                match (text arguments "state", current) with
                | Some "closed", Open ->
                    Closed { by = world.me; at = now (); reason = (match text arguments "state_reason" with Some "not_planned" -> Not_planned | _ -> Completed) }
                | Some "open", Closed _ -> Open
                | _, state -> state
              in
              match (find_issue n, find_pull n) with
              | Some i, _ ->
                  replace_issue
                    {
                      i with
                      title = Option.value ~default:i.title (text arguments "title");
                      body = Option.value ~default:i.body (text arguments "body");
                      labels = Option.value ~default:i.labels (strings_of arguments "labels");
                      assignees = Option.value ~default:i.assignees (strings_of arguments "assignees");
                      state = state_of i.state;
                    };
                  answer n
              | None, Some p ->
                  replace_pull
                    {
                      p with
                      title = Option.value ~default:p.title (text arguments "title");
                      body = Option.value ~default:p.body (text arguments "body");
                      labels = Option.value ~default:p.labels (strings_of arguments "labels");
                      assignees = Option.value ~default:p.assignees (strings_of arguments "assignees");
                    };
                  answer n
              | None, None -> Error (missing "issue" (Tool.Numbered n)))
          | other -> Error (failure "unknown_method" (Tool.Named other) ("Unknown method " ^ other)));
    };
    {
      name = "add_issue_comment";
      about = "Add a comment to a specific issue in a GitHub repository. Use this tool to add comments to pull requests as well.";
      access = Changes;
      fields =
        [
          required "owner" `String "Repository owner"; required "repo" `String "Repository name"; required "issue_number" `Integer "Issue or pull request number to comment on";
          optional "body" `String "Comment content";
        ];
      run =
        (fun arguments ->
          let* () = repository arguments in
          let* n = required_number arguments "issue_number" in
          let* body = given arguments "body" in
          let c = new_comment world.me body in
          match (find_issue n, find_pull n) with
          | Some i, _ ->
              replace_issue { i with comments = i.comments @ [ c ] };
              Ok (Wire.comment_link_to_json {
                  id = (string_of_int c.id);
                  url = (Printf.sprintf "%s/issues/%d#issuecomment-%d" site n c.id);
                } :> Yojson.Safe.t)
          | None, Some p ->
              replace_pull { p with comments = p.comments @ [ c ] };
              Ok (Wire.comment_link_to_json {
                  id = (string_of_int c.id);
                  url = (Printf.sprintf "%s/pull/%d#issuecomment-%d" site n c.id);
                } :> Yojson.Safe.t)
          | None, None -> Error (missing "issue" (Tool.Numbered n)));
    };
    {
      name = "search_issues";
      about = "Search for issues in GitHub repositories using issues search syntax already scoped to is:issue.";
      access = Reads;
      fields =
        [
          required "query" `String "Search query using GitHub issues search syntax"; optional "owner" `String "Optional repository owner"; optional "repo" `String "Optional repository name";
          optional "sort" `String "Sort field"; optional "order" `String "Sort order"; optional "page" `Integer "Page number"; optional "perPage" `Integer "Results per page";
        ];
      run =
        (fun arguments ->
          let* query = given arguments "query" in
          Ok (search_result (page arguments (List.map issue_json (List.filter (issue_matches query) !issues)))));
    };
    {
      name = "list_label";
      about = "List labels from a repository.";
      access = Reads;
      fields = [ required "owner" `String "Repository owner"; required "repo" `String "Repository name"; optional "perPage" `Integer "Results per page"; optional "after" `String "Cursor" ];
      run =
        (fun arguments ->
          let* () = repository arguments in
          Ok
            (Wire.labels_to_json {
                labels = Derived.Foreign.taken (`List
                     (List.map
                        (fun (name, color, about) -> (Wire.label_node_to_json {
                            id = ("LA_" ^ String.sub (Digest.to_hex (Digest.string name)) 0 10);
                            name = name;
                            color = color;
                            description = about;
                          } :> Yojson.Safe.t))
                        world.labels));
                total_count = (List.length world.labels);
              } :> Yojson.Safe.t));
    };
    {
      name = "list_repository_collaborators";
      about = "List collaborators of a repository.";
      access = Reads;
      fields = [ required "owner" `String "Repository owner"; required "repo" `String "Repository name"; optional "affiliation" `String "outside, direct or all" ];
      run =
        (fun arguments ->
          let* () = repository arguments in
          Ok (`List (List.map (fun (login, role) -> (Wire.collaborator_to_json {
              login = login;
              id = (Hashtbl.hash login mod 9_000_000);
              role_name = role;
            } :> Yojson.Safe.t)) world.collaborators)));
    };
    {
      name = "list_pull_requests";
      about = "List pull requests in a GitHub repository. If the user specifies an author, then DO NOT use this tool and use the search_pull_requests tool instead.";
      access = Reads;
      fields =
        [
          required "owner" `String "Repository owner"; required "repo" `String "Repository name"; optional "state" (`Choice [ "open"; "closed"; "all" ]) "Filter by state";
          optional "head" `String "Filter by head user/org and branch"; optional "base" `String "Filter by base branch"; optional "sort" `String "Sort by";
          optional "direction" `String "Sort direction"; optional "page" `Integer "Page number"; optional "perPage" `Integer "Results per page";
        ];
      run =
        (fun arguments ->
          let* () = repository arguments in
          let state = Option.value ~default:"open" (text arguments "state") in
          let kept =
            List.filter
              (fun (p : pull) ->
                (state = "all" || pull_state p = state)
                && Option.fold ~none:true ~some:(fun h -> p.head = h || String.ends_with ~suffix:(":" ^ p.head) h) (text arguments "head")
                && Option.fold ~none:true ~some:(fun b -> p.base = b) (text arguments "base"))
              !pulls
          in
          Ok (`List (page arguments (List.map pull_json kept))));
    };
    {
      name = "pull_request_read";
      about = "Get information on a specific pull request in a GitHub repository.";
      access = Reads;
      fields =
        [
          required "method"
            (`Choice [ "get"; "get_diff"; "get_status"; "get_files"; "get_commits"; "get_review_comments"; "get_reviews"; "get_comments"; "get_check_runs" ])
            "Action to specify what pull request data needs to be retrieved from GitHub";
          required "owner" `String "Repository owner"; required "repo" `String "Repository name"; required "pullNumber" `Integer "Pull request number";
          optional "page" `Integer "Page number"; optional "perPage" `Integer "Results per page"; optional "after" `String "Cursor for get_review_comments";
        ];
      run =
        (fun arguments ->
          let* () = repository arguments in
          let* meth = given arguments "method" in
          let* p = pull_of arguments in
          match meth with
          | "get" -> Ok (pull_json p)
          | "get_diff" -> Ok (`String (diff_of p))
          | "get_status" ->
              let head = Option.fold ~none:"" ~some:(fun (c : commit) -> c.sha) (List.nth_opt (List.rev p.commits) 0) in
              let preview = match p.state with Draft -> [] | _ -> [ ("success", "Vercel", "Deployment has completed", Printf.sprintf "https://vercel.com/taxonomy-team/taxonomy/pr-%d" p.number) ] in
              Ok
                (Wire.pull_statuses_to_json {
                    state = (match preview with [] -> "pending" | _ -> "success");
                    sha = head;
                    total_count = (List.length preview);
                    statuses = Derived.Foreign.taken (`List
                         (List.map
                            (fun (state, context, description, target) ->
                              (Wire.pull_status_to_json {
                                  state = state;
                                  context = context;
                                  description = description;
                                  target_url = target;
                                  created_at = p.created;
                                  updated_at = p.created;
                                } :> Yojson.Safe.t))
                            preview));
                  } :> Yojson.Safe.t)
          | "get_files" ->
              Ok
                (`List
                   (List.map
                      (fun (f : file) ->
                        let plus, minus = counted f.patch in
                        (Wire.pull_file_to_json
                           {
                             filename = f.path;
                             status = (match f.change with Added -> "added" | Modified -> "modified" | Removed -> "removed" | Renamed _ -> "renamed");
                             additions = plus;
                             deletions = minus;
                             changes = plus + minus;
                             patch = f.patch;
                             previous_filename = (match f.change with Renamed old -> Some old | _ -> None);
                           }
                          :> Yojson.Safe.t))
                      p.files))
          | "get_commits" ->
              Ok
                (`List
                   (List.map
                      (fun (c : commit) ->
                        (Wire.pull_commit_to_json {
                            sha = c.sha;
                            html_url = (Printf.sprintf "%s/pull/%d/commits/%s" site p.number c.sha);
                            message = c.message;
                            author = {
                              name = c.author;
                              email = (c.author ^ "@users.noreply.github.com");
                              date = c.date;
                            };
                          } :> Yojson.Safe.t))
                      p.commits))
          | "get_review_comments" ->
              Ok
                (Wire.review_page_to_json {
                    review_threads = Derived.Foreign.taken (`List (List.map (thread_json p) p.threads));
                    total_count = (List.length p.threads);
                    page_info = {
                      has_next_page = false;
                      has_previous_page = false;
                      start_cursor = "";
                      end_cursor = "";
                    };
                  } :> Yojson.Safe.t)
          | "get_reviews" -> Ok (`List (List.mapi (review_json p) p.reviews))
          | "get_comments" -> Ok (`List (List.map (comment_json "pull" p.number) p.comments))
          | "get_check_runs" -> let found = check_runs p in Ok (Wire.check_runs_to_json {
              total_count = (List.length found);
              check_runs = Derived.Foreign.taken (`List found);
            } :> Yojson.Safe.t)
          | other -> Error (failure "unknown_method" (Tool.Named other) ("Unknown method " ^ other)));
    };
    {
      name = "pull_request_review_write";
      about = "Create and/or submit, delete review of a pull request, or resolve and unresolve a review thread.";
      access = Changes;
      fields =
        [
          required "method" (`Choice [ "create"; "submit_pending"; "delete_pending"; "resolve_thread"; "unresolve_thread" ]) "The write operation to perform on pull request review";
          required "owner" `String "Repository owner"; required "repo" `String "Repository name"; required "pullNumber" `Integer "Pull request number";
          optional "body" `String "Review comment text"; optional "event" (`Choice [ "APPROVE"; "REQUEST_CHANGES"; "COMMENT" ]) "Review action to perform";
          optional "commitID" `String "SHA of commit to review"; optional "threadId" `String "The node ID of the review thread";
        ];
      run =
        (fun arguments ->
          let* () = repository arguments in
          let* meth = given arguments "method" in
          let* p = pull_of arguments in
          let verdict_of = function
            | Some "APPROVE" -> Ok Approved
            | Some "REQUEST_CHANGES" -> Ok Changes_requested
            | Some "COMMENT" -> Ok Commented
            | Some other -> Error (failure "invalid_event" (Tool.Named other) ("Unknown review event " ^ other))
            | None -> Error (failure "missing_argument" (Tool.Named "event") "Missing argument event")
          in
          let submit verdict body comments =
            let at = now () in
            let threads = List.map (fun (id, path, line, side, said) -> { path; line; side; resolution = Unresolved; replies = [ { id; author = world.me; at; body = said } ] }) comments in
            replace_pull
              {
                p with
                reviews = p.reviews @ [ { reviewer = world.me; verdict; at; body } ];
                requested = List.filter (fun r -> r <> world.me) p.requested;
                threads = p.threads @ threads;
              };
            Hashtbl.remove pending p.number;
            Ok
              (respond
                 ~state:(match verdict with Approved -> "APPROVED" | Changes_requested -> "CHANGES_REQUESTED" | Commented -> "COMMENTED")
                 ~user:(user world.me) "pull request review submitted successfully")
          in
          let toggled resolution =
            let* wanted = given arguments "threadId" in
            if List.exists (fun t -> thread_id t = wanted) p.threads then begin
              replace_pull { p with threads = List.map (fun t -> if thread_id t = wanted then { t with resolution } else t) p.threads };
              Ok (respond ~thread_id:wanted (match resolution with Resolved -> "review thread resolved successfully" | Unresolved -> "review thread unresolved successfully"))
            end
            else Error (missing "review thread" (Tool.Named wanted))
          in
          match meth with
          | "create" -> (
              match text arguments "event" with
              | None ->
                  if Hashtbl.mem pending p.number then Error (failure "pending_review_exists" (Tool.Numbered p.number) "You already have a pending review on this pull request")
                  else begin
                    Hashtbl.replace pending p.number (Option.value ~default:"" (text arguments "body"), []);
                    Ok (respond "pending pull request review created successfully")
                  end
              | given ->
                  let* verdict = verdict_of given in
                  let _, comments = Option.value ~default:("", []) (Hashtbl.find_opt pending p.number) in
                  submit verdict (Option.value ~default:"" (text arguments "body")) comments)
          | "submit_pending" -> (
              match Hashtbl.find_opt pending p.number with
              | None -> Error (failure "no_pending_review" (Tool.Numbered p.number) "No pending review to submit")
              | Some (started, comments) ->
                  let* verdict = verdict_of (text arguments "event") in
                  submit verdict (Option.value ~default:started (text arguments "body")) (List.rev comments))
          | "delete_pending" ->
              if Hashtbl.mem pending p.number then begin
                Hashtbl.remove pending p.number;
                Ok (respond "pending pull request review deleted successfully")
              end
              else Error (failure "no_pending_review" (Tool.Numbered p.number) "No pending review to delete")
          | "resolve_thread" -> toggled Resolved
          | "unresolve_thread" -> toggled Unresolved
          | other -> Error (failure "unknown_method" (Tool.Named other) ("Unknown method " ^ other)));
    };
    {
      name = "add_comment_to_pending_review";
      about = "Add review comment to the requester's latest pending pull request review.";
      access = Changes;
      fields =
        [
          required "owner" `String "Repository owner"; required "repo" `String "Repository name"; required "pullNumber" `Integer "Pull request number";
          required "path" `String "The relative path to the file that necessitates a comment"; required "body" `String "The text of the review comment";
          required "subjectType" (`Choice [ "FILE"; "LINE" ]) "The level at which the comment is targeted"; optional "line" `Integer "The line of the blob in the pull request diff";
          optional "side" (`Choice [ "LEFT"; "RIGHT" ]) "The side of the diff to comment on"; optional "startLine" `Integer "For multi-line comments, the first line";
          optional "startSide" (`Choice [ "LEFT"; "RIGHT" ]) "For multi-line comments, the starting side";
        ];
      run =
        (fun arguments ->
          let* () = repository arguments in
          let* p = pull_of arguments in
          let* path = given arguments "path" in
          let* body = given arguments "body" in
          match Hashtbl.find_opt pending p.number with
          | None -> Error (failure "no_pending_review" (Tool.Numbered p.number) "No pending review: create one with pull_request_review_write first")
          | Some (started, comments) ->
              let side = match text arguments "side" with Some "LEFT" -> Left | _ -> Right in
              Hashtbl.replace pending p.number (started, (next () * 100, path, Option.value ~default:1 (number_of arguments "line"), side, body) :: comments);
              Ok (respond "pull request review comment successfully added to pending review"));
    };
    {
      name = "add_reply_to_pull_request_comment";
      about = "Add a reply to an existing pull request comment.";
      access = Changes;
      fields =
        [
          required "owner" `String "Repository owner"; required "repo" `String "Repository name"; optional "pullNumber" `Integer "Pull request number";
          required "commentId" `Integer "The numeric ID of the pull request review comment to reply to"; optional "body" `String "The text of the reply";
        ];
      run =
        (fun arguments ->
          let* () = repository arguments in
          let* id = required_number arguments "commentId" in
          let* body = given arguments "body" in
          match List.find_opt (fun (p : pull) -> List.exists (fun (t : thread) -> List.exists (fun (c : comment) -> c.id = id) t.replies) p.threads) !pulls with
          | None -> Error (missing "comment" (Tool.Numbered id))
          | Some p ->
              let c = new_comment world.me body in
              replace_pull { p with threads = List.map (fun (t : thread) -> if List.exists (fun (r : comment) -> r.id = id) t.replies then { t with replies = t.replies @ [ c ] } else t) p.threads };
              Ok (Wire.review_comment_link_to_json {
                  id = c.id;
                  url = (Printf.sprintf "%s/pull/%d#discussion_r%d" site p.number c.id);
                } :> Yojson.Safe.t));
    };
    {
      name = "merge_pull_request";
      about = "Merge a pull request in a GitHub repository.";
      access = Changes;
      fields =
        [
          required "owner" `String "Repository owner"; required "repo" `String "Repository name"; required "pullNumber" `Integer "Pull request number";
          optional "merge_method" (`Choice [ "merge"; "squash"; "rebase" ]) "Merge method"; optional "commit_title" `String "Title for merge commit";
          optional "commit_message" `String "Extra detail for merge commit"; optional "expectedHeadSha" `String "The expected SHA of the pull request's HEAD ref";
        ];
      run =
        (fun arguments ->
          let* () = repository arguments in
          let* p = pull_of arguments in
          match mergeable p with
          | "clean" ->
              let at = now () in
              let method_ = Option.value ~default:"merge" (text arguments "merge_method") in
              let title =
                Option.value
                  ~default:(match method_ with "squash" -> Printf.sprintf "%s (#%d)" p.title p.number | _ -> Printf.sprintf "Merge pull request #%d from %s/%s" p.number owner_name p.head)
                  (text arguments "commit_title")
              in
              let merged = { sha = sha (title ^ at); message = title; author = world.me; date = at; files = List.map (fun (f : file) -> f.path) p.files } in
              commits := merged :: !commits;
              branches := List.map (fun (name, head, protection) -> if name = p.base then (name, merged.sha, protection) else (name, head, protection)) !branches;
              replace_pull { p with state = Merged { by = world.me; at } };
              List.iter
                (fun (i : issue) -> if List.mem p.number i.closing && i.state = Open then replace_issue { i with state = Closed { by = world.me; at; reason = Completed } })
                !issues;
              Ok (Wire.merged_pull_to_json {
                  sha = merged.sha;
                  merged = true;
                  message = "Pull Request successfully merged";
                } :> Yojson.Safe.t)
          | state -> Error (failure "not_mergeable" (Tool.Described (Wire.unmergeable_to_json {
              pull_number = p.number;
              mergeable_state = state;
            })) "Pull Request is not mergeable"));
    };
    {
      name = "create_pull_request";
      about = "Create a new pull request in a GitHub repository.";
      access = Changes;
      fields =
        [
          required "owner" `String "Repository owner"; required "repo" `String "Repository name"; required "title" `String "PR title"; optional "body" `String "PR description";
          required "head" `String "Branch containing changes"; required "base" `String "Branch to merge into"; optional "draft" `Boolean "Create as draft PR";
          optional "maintainer_can_modify" `Boolean "Allow maintainer edits"; optional "reviewers" `Strings "GitHub usernames to request reviews from";
        ];
      run =
        (fun arguments ->
          let* () = repository arguments in
          let* title = given arguments "title" in
          let* head = given arguments "head" in
          let* base = given arguments "base" in
          if List.exists (fun (p : pull) -> p.head = head && pull_state p = "open") !pulls then
            Error (failure "already_exists" (Tool.Named head) ("A pull request already exists for " ^ owner_name ^ ":" ^ head))
          else if head = base then Error (failure "validation_failed" (Tool.Named head) "The head and base branches are the same")
          else
            let number = 1 + List.fold_left (fun top (i : issue) -> max top i.number) (List.fold_left (fun top (p : pull) -> max top p.number) 0 !pulls) !issues in
            let local_files =
              Option.fold ~none:[]
                ~some:(fun names ->
                  List.filter_map
                    (fun line ->
                      match String.split_on_char '\t' line with
                      | [ status; path ] ->
                          let whole = Option.value ~default:"" (git [ "diff"; "--unified=3"; base ^ "..." ^ head; "--"; path ]) in
                          let hunks = match String.index_opt whole '@' with Some at -> String.sub whole at (String.length whole - at) | None -> "" in
                          Some { path; change = (match status with "A" -> Added | "D" -> Removed | _ -> Modified); patch = String.trim hunks }
                      | _ -> None)
                    (String.split_on_char '\n' names))
                (git [ "diff"; "--name-status"; "--no-renames"; base ^ "..." ^ head ])
            in
            let local_commits =
              Option.fold ~none:[]
                ~some:(fun output ->
                  List.filter_map
                    (fun line ->
                      match String.split_on_char '\x1f' line with
                      | [ sha; author; date; subject ] -> Some { sha; message = subject; author; date; files = [] }
                      | _ -> None)
                    (String.split_on_char '\n' output))
                (git [ "log"; "--reverse"; "--format=%H%x1f%an%x1f%aI%x1f%s"; base ^ ".." ^ head ])
            in
            pulls :=
              {
                number;
                title;
                author = world.me;
                state = (if flag arguments "draft" ~set:true ~unset:false then Draft else Ready);
                head;
                base;
                labels = [];
                assignees = [ world.me ];
                requested = Option.value ~default:[] (strings_of arguments "reviewers");
                milestone = None;
                created = now ();
                body = Option.value ~default:"" (text arguments "body");
                commits = local_commits;
                files = local_files;
                reviews = [];
                threads = [];
                comments = [];
              }
              :: !pulls;
            if not (List.exists (fun (name, _, _) -> name = head) !branches) then branches := !branches @ [ (head, sha head, `Open) ];
            Ok (Wire.created_issue_to_json {
                id = (string_of_int (number * 7919));
                url = (Printf.sprintf "%s/pull/%d" site number);
                number = number;
              } :> Yojson.Safe.t));
    };
    {
      name = "update_pull_request";
      about = "Update an existing pull request in a GitHub repository.";
      access = Changes;
      fields =
        [
          required "owner" `String "Repository owner"; required "repo" `String "Repository name"; required "pullNumber" `Integer "Pull request number to update";
          optional "title" `String "New title"; optional "body" `String "New description"; optional "state" (`Choice [ "open"; "closed" ]) "New state";
          optional "draft" `Boolean "Mark pull request as draft (true) or ready for review (false)"; optional "base" `String "New base branch name";
          optional "reviewers" `Strings "GitHub usernames to request reviews from";
        ];
      run =
        (fun arguments ->
          let* () = repository arguments in
          let* p = pull_of arguments in
          let state =
            match (text arguments "state", Option.value ~default:`Null (By_fields.field arguments "draft"), p.state) with
            | Some "closed", _, (Draft | Ready) -> Shut (now ())
            | Some "open", _, Shut _ -> Ready
            | _, `Bool false, Draft -> Ready
            | _, `Bool true, Ready -> Draft
            | _, _, state -> state
          in
          let updated =
            {
              p with
              title = Option.value ~default:p.title (text arguments "title");
              body = Option.value ~default:p.body (text arguments "body");
              base = Option.value ~default:p.base (text arguments "base");
              requested = List.sort_uniq compare (p.requested @ Option.value ~default:[] (strings_of arguments "reviewers"));
              state;
            }
          in
          replace_pull updated;
          Ok (pull_json updated));
    };
    {
      name = "search_pull_requests";
      about = "Search for pull requests in GitHub repositories using issues search syntax already scoped to is:pr.";
      access = Reads;
      fields =
        [
          required "query" `String "Search query using GitHub pull request search syntax"; optional "owner" `String "Optional repository owner";
          optional "repo" `String "Optional repository name"; optional "sort" `String "Sort field"; optional "order" `String "Sort order";
          optional "page" `Integer "Page number"; optional "perPage" `Integer "Results per page";
        ];
      run =
        (fun arguments ->
          let* query = given arguments "query" in
          Ok (search_result (page arguments (List.map pull_as_issue (List.filter (pull_matches query) !pulls)))));
    };
    {
      name = "search_code";
      about = "Fast and precise code search across ALL GitHub repositories using GitHub's native search engine.";
      access = Reads;
      fields =
        [
          required "query" `String "Search query: terms plus qualifiers such as repo:owner/repo, path:dir, language:typescript";
          optional "sort" `String "Sort field ('indexed' only)"; optional "order" `String "Sort order"; optional "page" `Integer "Page number"; optional "perPage" `Integer "Results per page";
        ];
      run =
        (fun arguments ->
          let* query = given arguments "query" in
          let parts = terms query in
          let words = List.filter (fun term -> Option.is_none (qualifier term)) parts in
          let paths = List.filter_map (fun term -> match qualifier term with Some ("path", p) -> Some p | _ -> None) parts in
          let languages = List.filter_map (fun term -> match qualifier term with Some ("language", l) -> Some (String.lowercase_ascii l) | _ -> None) parts in
          let extensions = function
            | "typescript" -> [ ".ts"; ".tsx" ]
            | "javascript" -> [ ".js"; ".jsx"; ".mjs" ]
            | "css" -> [ ".css" ]
            | "markdown" -> [ ".md"; ".mdx" ]
            | "json" -> [ ".json" ]
            | other -> [ "." ^ other ]
          in
          match words with
          | [] -> Ok (search_result [])
          | first :: rest ->
              let hits =
                Option.fold ~none:[]
                  ~some:(fun output ->
                    List.filter_map
                      (fun line ->
                        match String.index_opt line ':' with
                        | None -> None
                        | Some colon -> (
                            let path = String.sub line 0 colon and after = String.sub line (colon + 1) (String.length line - colon - 1) in
                            match String.index_opt after ':' with
                            | None -> None
                            | Some second -> Some (path, String.sub after (second + 1) (String.length after - second - 1))))
                      (String.split_on_char '\n' output))
                  (git ([ "grep"; "-n"; "-I"; "-i"; "-F"; "-e"; first ] @ match paths with [] -> [] | _ -> "--" :: paths))
              in
              let hits =
                List.filter
                  (fun (path, line) ->
                    List.for_all (fun word -> contains line word || contains path word) rest
                    && (languages = [] || List.exists (fun l -> List.exists (fun ext -> String.ends_with ~suffix:ext path) (extensions l)) languages))
                  hits
              in
              let files = List.sort_uniq compare (List.map fst hits) in
              Ok
                (search_result
                   (page arguments
                      (List.map
                         (fun path ->
                           let lines = List.filter_map (fun (p, line) -> if p = path then Some line else None) hits in
                           let fragment = String.concat "\n" (List.filteri (fun i _ -> i < 3) lines) in
                           (Wire.code_match_to_json {
                               name = (Filename.basename path);
                               path = path;
                               sha = (String.trim (Option.value ~default:"" (git [ "rev-parse"; "HEAD:" ^ path ])));
                               repository = full_name;
                               text_matches = Derived.Foreign.taken (`List
                                   [
                                     (Wire.matched_fragment_to_json {
                                         fragment = fragment;
                                         matches = Derived.Foreign.taken (`List (List.map (fun word -> (Wire.matched_term_to_json {
                                             text = word;
                                           } :> Yojson.Safe.t)) words));
                                       } :> Yojson.Safe.t);
                                   ]);
                             } :> Yojson.Safe.t))
                         files))));
    };
    {
      name = "actions_list";
      about = "List GitHub Actions workflows, workflow runs, jobs of a run, or artifacts of a run.";
      access = Reads;
      fields =
        [
          required "method" (`Choice [ "list_workflows"; "list_workflow_runs"; "list_workflow_jobs"; "list_workflow_run_artifacts" ]) "The action to perform";
          required "owner" `String "Repository owner"; required "repo" `String "Repository name";
          optional "resource_id" `String "A workflow id or file name for list_workflow_runs, a run id for list_workflow_jobs and list_workflow_run_artifacts";
          optional "workflow_runs_filter" `Object "Filters for workflow runs: actor, branch, event, status"; optional "workflow_jobs_filter" `Object "Filters for workflow jobs: filter (latest or all)";
          optional "page" `Integer "Page number"; optional "perPage" `Integer "Results per page";
        ];
      run =
        (fun arguments ->
          let* () = repository arguments in
          let* meth = given arguments "method" in
          let resource = match Option.value ~default:`Null (By_fields.field arguments "resource_id") with `String s -> Some s | `Int n -> Some (string_of_int n) | _ -> None in
          let run_of_resource () =
            let* id = Option.to_result ~none:(failure "missing_argument" (Tool.Named "resource_id") "Missing argument resource_id") (Option.bind resource int_of_string_opt) in
            Option.to_result ~none:(missing "workflow run" (Tool.Numbered id)) (run_by id)
          in
          match meth with
          | "list_workflows" ->
              Ok
                (Wire.workflows_to_json {
                    total_count = (List.length world.workflows);
                    workflows = Derived.Foreign.taken (`List
                         (List.map
                            (fun (w : workflow) ->
                              (Wire.workflow_details_to_json {
                                  id = w.id;
                                  name = w.name;
                                  path = w.path;
                                  state = "active";
                                  html_url = (site ^ "/actions/workflows/" ^ Filename.basename w.path);
                                  created_at = "2023-02-01T10:00:00Z";
                                  updated_at = "2026-11-01T10:00:00Z";
                                } :> Yojson.Safe.t))
                            world.workflows));
                  } :> Yojson.Safe.t)
          | "list_workflow_runs" ->
              let filter key = Option.bind (By_fields.field arguments "workflow_runs_filter") (fun fields -> text fields key) in
              let workflow =
                Option.bind resource (fun given ->
                    List.find_map (fun (w : workflow) -> if string_of_int w.id = given || Filename.basename w.path = given || w.name = given then Some w.id else None) world.workflows)
              in
              let kept =
                List.filter
                  (fun (r : run) ->
                    Option.fold ~none:true ~some:(fun id -> r.workflow = id) workflow
                    && Option.fold ~none:true ~some:(fun b -> r.branch = b) (filter "branch")
                    && Option.fold ~none:true ~some:(fun a -> r.actor = a) (filter "actor")
                    && Option.fold ~none:true ~some:(fun e -> r.event = e) (filter "event")
                    && Option.fold ~none:true
                         ~some:(fun s ->
                           match (s, r.progress) with
                           | "queued", Queued | "in_progress", In_progress | "completed", Completed _ -> true
                           | "success", Completed Success | "failure", Completed Failure | "cancelled", Completed Cancelled -> true
                           | _ -> false)
                         (filter "status"))
                  !runs
              in
              Ok (Wire.workflow_runs_to_json {
                  total_count = (List.length kept);
                  workflow_runs = Derived.Foreign.taken (`List (page arguments (List.map run_json kept)));
                } :> Yojson.Safe.t)
          | "list_workflow_jobs" ->
              let* r = run_of_resource () in
              let kept = List.filter (fun (job : job) -> job.run = r.id) !jobs in
              Ok (Wire.jobs_to_json {
                  total_count = (List.length kept);
                  jobs = Derived.Foreign.taken (`List (List.map job_json kept));
                } :> Yojson.Safe.t)
          | "list_workflow_run_artifacts" ->
              let* r = run_of_resource () in
              let kept = List.filter (fun (a : artifact) -> a.run = r.id) world.artifacts in
              Ok
                (Wire.artifacts_to_json {
                    total_count = (List.length kept);
                    artifacts = Derived.Foreign.taken (`List
                         (List.map
                            (fun (a : artifact) ->
                              (Wire.artifact_to_json {
                                  id = a.id;
                                  name = a.name;
                                  size_in_bytes = a.bytes;
                                  expired = false;
                                  created_at = r.started;
                                  expires_at = (iso_of (epoch_of r.started + (90 * 86400)));
                                  archive_download_url = (Printf.sprintf "%s/actions/artifacts/%d/zip" api a.id);
                                  workflow_run = {
                                    id = r.id;
                                    head_branch = r.branch;
                                    head_sha = r.sha;
                                  };
                                } :> Yojson.Safe.t))
                            kept));
                  } :> Yojson.Safe.t)
          | other -> Error (failure "unknown_method" (Tool.Named other) ("Unknown method " ^ other)));
    };
    {
      name = "actions_get";
      about = "Get details about specific GitHub Actions resources: a workflow, a run, a job, a run's usage, an artifact's download URL, or a run's logs URL.";
      access = Reads;
      fields =
        [
          required "method"
            (`Choice [ "get_workflow"; "get_workflow_run"; "get_workflow_job"; "download_workflow_run_artifact"; "get_workflow_run_usage"; "get_workflow_run_logs_url" ])
            "The method to execute";
          required "owner" `String "Repository owner"; required "repo" `String "Repository name"; required "resource_id" `String "The unique identifier of the resource";
        ];
      run =
        (fun arguments ->
          let* () = repository arguments in
          let* meth = given arguments "method" in
          let* resource = match Option.value ~default:`Null (By_fields.field arguments "resource_id") with `String s -> Ok s | `Int n -> Ok (string_of_int n) | _ -> Error (failure "missing_argument" (Tool.Named "resource_id") "Missing argument resource_id") in
          let id = Option.value ~default:0 (int_of_string_opt resource) in
          match meth with
          | "get_workflow" ->
              Option.to_result ~none:(missing "workflow" (Tool.Named resource))
                (Option.map
                   (fun (w : workflow) -> (Wire.workflow_to_json {
                       id = w.id;
                       name = w.name;
                       path = w.path;
                       state = "active";
                     } :> Yojson.Safe.t))
                   (List.find_opt (fun (w : workflow) -> w.id = id || Filename.basename w.path = resource) world.workflows))
          | "get_workflow_run" -> Option.to_result ~none:(missing "workflow run" (Tool.Numbered id)) (Option.map run_json (run_by id))
          | "get_workflow_job" -> Option.to_result ~none:(missing "job" (Tool.Numbered id)) (Option.map job_json (List.find_opt (fun (j : job) -> j.id = id) !jobs))
          | "get_workflow_run_usage" ->
              let* r = Option.to_result ~none:(missing "workflow run" (Tool.Numbered id)) (run_by id) in
              let total = List.fold_left (fun t (j : job) -> if j.run = r.id then t + List.fold_left (fun s (st : step) -> s + st.seconds) 0 j.steps else t) 0 !jobs in
              Ok (Wire.run_cost_to_json {
                  billable = {
                    ubuntu = {
                      total_ms = (total * 1000);
                      jobs = (List.length (List.filter (fun (j : job) -> j.run = r.id) !jobs));
                    };
                  };
                  run_duration_ms = (total * 1000);
                } :> Yojson.Safe.t)
          | "download_workflow_run_artifact" ->
              Option.to_result ~none:(missing "artifact" (Tool.Numbered id))
                (Option.map
                   (fun (a : artifact) ->
                     (Wire.artifact_url_to_json {
                         artifact_id = a.id;
                         download_url = (Printf.sprintf "https://pipelines.actions.githubusercontent.com/%s/artifacts/%d.zip" repo_name a.id);
                         message = "Artifact is available for download";
                         note = "The URL expires after a short time";
                       } :> Yojson.Safe.t))
                   (List.find_opt (fun (a : artifact) -> a.id = id) world.artifacts))
          | "get_workflow_run_logs_url" ->
              let* r = Option.to_result ~none:(missing "workflow run" (Tool.Numbered id)) (run_by id) in
              Ok (Wire.run_logs_to_json {
                  logs_url = (Printf.sprintf "%s/actions/runs/%d/logs" api r.id);
                  message = "Workflow run logs are available for download";
                } :> Yojson.Safe.t)
          | other -> Error (failure "unknown_method" (Tool.Named other) ("Unknown method " ^ other)));
    };
    {
      name = "actions_run_trigger";
      about = "Trigger GitHub Actions workflow operations: run a workflow, re-run a run or its failed jobs, cancel a run, delete a run's logs.";
      access = Changes;
      fields =
        [
          required "method" (`Choice [ "run_workflow"; "rerun_workflow_run"; "rerun_failed_jobs"; "cancel_workflow_run"; "delete_workflow_run_logs" ]) "The method to execute";
          required "owner" `String "Repository owner"; required "repo" `String "Repository name"; optional "run_id" `Integer "The ID of the workflow run";
          optional "workflow_id" `String "The workflow ID or file name, for run_workflow"; optional "ref" `String "The git reference, for run_workflow";
          optional "inputs" `Object "Inputs the workflow accepts, for run_workflow";
        ];
      run =
        (fun arguments ->
          let* () = repository arguments in
          let* meth = given arguments "method" in
          let operated r message = Ok (Wire.run_accepted_to_json {
              message = message;
              run_id = r;
              status = "accepted";
              status_code = 201;
            } :> Yojson.Safe.t) in
          let run_given () =
            let* id = required_number arguments "run_id" in
            Option.to_result ~none:(missing "workflow run" (Tool.Numbered id)) (run_by id)
          in
          match meth with
          | "run_workflow" ->
              let* wanted = given arguments "workflow_id" in
              let* reference = given arguments "ref" in
              let* w =
                Option.to_result ~none:(missing "workflow" (Tool.Named wanted))
                  (List.find_opt (fun (w : workflow) -> string_of_int w.id = wanted || Filename.basename w.path = wanted || w.name = wanted) world.workflows)
              in
              let id = 4200 + next () in
              let number = 1 + List.fold_left (fun top (r : run) -> if r.workflow = w.id then max top r.number else top) 0 !runs in
              runs := { id; workflow = w.id; number; title = w.name; branch = reference; sha = sha (reference ^ string_of_int id); event = "workflow_dispatch"; actor = world.me; started = now (); progress = Queued; pull = None } :: !runs;
              Ok (Wire.run_queued_to_json {
                  message = "Workflow run has been queued";
                  workflow_id = wanted;
                  ref_ = reference;
                  status = "queued";
                  status_code = 204;
                } :> Yojson.Safe.t)
          | "rerun_workflow_run" ->
              let* r = run_given () in
              (match r.progress with
              | Completed _ ->
                  rerun ~only_failed:false r;
                  operated r.id "Workflow run has been queued for re-run"
              | Queued | In_progress -> Error (failure "not_rerunnable" (Tool.Numbered r.id) "This workflow run cannot be re-run while it is running"))
          | "rerun_failed_jobs" ->
              let* r = run_given () in
              (match r.progress with
              | Completed (Failure | Cancelled) ->
                  rerun ~only_failed:true r;
                  operated r.id "Failed jobs have been queued for re-run"
              | _ -> Error (failure "no_failed_jobs" (Tool.Numbered r.id) "This workflow run has no failed jobs"))
          | "cancel_workflow_run" ->
              let* r = run_given () in
              (match r.progress with
              | Queued | In_progress ->
                  runs := List.map (fun (x : run) -> if x.id = r.id then { x with progress = Completed Cancelled } else x) !runs;
                  jobs :=
                    List.map
                      (fun (job : job) ->
                        if job.run = r.id then
                          { job with steps = List.map (fun (s : step) -> match s.progress with Completed _ -> s | Queued | In_progress -> { s with progress = Completed Cancelled }) job.steps }
                        else job)
                      !jobs;
                  operated r.id "Workflow run has been cancelled"
              | Completed _ -> Error (failure "not_cancellable" (Tool.Numbered r.id) "Cannot cancel a workflow run that is completed"))
          | "delete_workflow_run_logs" ->
              let* r = run_given () in
              operated r.id "Workflow run logs have been deleted"
          | other -> Error (failure "unknown_method" (Tool.Named other) ("Unknown method " ^ other)));
    };
    {
      name = "get_job_logs";
      about = "Download logs for a specific workflow job or efficiently get all failed job logs for a workflow run.";
      access = Reads;
      fields =
        [
          required "owner" `String "Repository owner"; required "repo" `String "Repository name"; optional "job_id" `Integer "The unique identifier of the workflow job";
          optional "run_id" `Integer "Workflow run id (required when using failed_only)"; optional "failed_only" `Boolean "When true, gets logs for all failed jobs in run_id";
          optional "return_content" `Boolean "Returns actual log content instead of URLs"; optional "tail_lines" `Integer "Number of lines to return from the end of the log";
        ];
      run =
        (fun arguments ->
          let* () = repository arguments in
          let content = flag arguments "return_content" ~set:true ~unset:false in
          let tail text =
            match number_of arguments "tail_lines" with
            | None -> text
            | Some n ->
                let all = String.split_on_char '\n' text in
                String.concat "\n" (List.filteri (fun i _ -> i >= List.length all - n) all)
          in
          let one (job : job) =
            let full = log_of job in
            if content then
              (Wire.job_log_content_to_json {
                  job_id = job.id;
                  job_name = job.name;
                  logs_content = (tail full);
                  message = "Job logs content retrieved successfully";
                  original_length = (List.length (String.split_on_char '\n' full));
                } :> Yojson.Safe.t)
            else (Wire.job_log_url_to_json {
                job_id = job.id;
                job_name = job.name;
                logs_url = (Printf.sprintf "%s/actions/jobs/%d/logs" api job.id);
                message = "Job logs are available for download";
                note = "The URL expires after a short time";
              } :> Yojson.Safe.t)
          in
          match (number_of arguments "job_id", flag arguments "failed_only" ~set:true ~unset:false, number_of arguments "run_id") with
          | Some id, _, _ -> Option.to_result ~none:(missing "job" (Tool.Numbered id)) (Option.map one (List.find_opt (fun (j : job) -> j.id = id) !jobs))
          | None, true, Some r ->
              let all = List.filter (fun (j : job) -> j.run = r) !jobs in
              let failed = List.filter (fun j -> match job_progress j with Completed Failure -> true | _ -> false) all in
              Ok
                (Wire.failed_jobs_to_json {
                    failed_jobs = (List.length failed);
                    logs = Derived.Foreign.taken (`List (List.map one failed));
                    message = (Printf.sprintf "Retrieved logs for %d failed jobs" (List.length failed));
                    run_id = r;
                    total_jobs = (List.length all);
                    return_format = {
                      content = content;
                      urls = (not content);
                    };
                  } :> Yojson.Safe.t)
          | None, true, None -> Error (failure "missing_argument" (Tool.Named "run_id") "run_id is required when failed_only is true")
          | None, false, _ -> Error (failure "missing_argument" (Tool.Named "job_id") "job_id is required when failed_only is false"));
    };
    {
      name = "list_notifications";
      about = "Lists all GitHub notifications for the authenticated user, including unread notifications, mentions, review requests, assignments, and updates on issues or pull requests.";
      access = Reads;
      fields =
        [
          optional "filter" (`Choice [ "default"; "include_read_notifications"; "only_participating" ]) "Filter notifications";
          optional "since" `String "Only show notifications updated after the given time"; optional "before" `String "Only show notifications updated before the given time";
          optional "owner" `String "Optional repository owner"; optional "repo" `String "Optional repository name"; optional "page" `Integer "Page number"; optional "perPage" `Integer "Results per page";
        ];
      run =
        (fun arguments ->
          let kept =
            match text arguments "filter" with
            | Some "include_read_notifications" -> !notifications
            | Some "only_participating" -> List.filter (fun (n : notification) -> n.unread = `Unread && List.mem n.reason [ "mention"; "review_requested"; "author"; "assign"; "comment" ]) !notifications
            | _ -> List.filter (fun (n : notification) -> n.unread = `Unread) !notifications
          in
          Ok (`List (page arguments (List.map notification_json kept))));
    };
    {
      name = "get_notification_details";
      about = "Get detailed information for a specific GitHub notification.";
      access = Reads;
      fields = [ required "notificationID" `String "The ID of the notification" ];
      run =
        (fun arguments ->
          let* id = given arguments "notificationID" in
          Option.to_result ~none:(missing "notification" (Tool.Named id)) (Option.map notification_json (List.find_opt (fun (n : notification) -> n.thread = id) !notifications)));
    };
    {
      name = "dismiss_notification";
      about = "Dismiss a notification by marking it as read or done.";
      access = Changes;
      fields = [ required "threadID" `String "The ID of the notification thread"; required "state" (`Choice [ "read"; "done" ]) "The new state of the notification" ];
      run =
        (fun arguments ->
          let* id = given arguments "threadID" in
          let* state = given arguments "state" in
          if not (List.exists (fun (n : notification) -> n.thread = id) !notifications) then Error (missing "notification" (Tool.Named id))
          else begin
            (match state with
            | "done" -> notifications := List.filter (fun (n : notification) -> n.thread <> id) !notifications
            | _ -> notifications := List.map (fun (n : notification) -> if n.thread = id then { n with unread = `Read } else n) !notifications);
            Ok (respond (Printf.sprintf "Notification marked as %s" state))
          end);
    };
    {
      name = "mark_all_notifications_read";
      about = "Mark all notifications as read.";
      access = Changes;
      fields = [ optional "lastReadAt" `String "Describes the last point that notifications were checked"; optional "owner" `String "Optional repository owner"; optional "repo" `String "Optional repository name" ];
      run =
        (fun _ ->
          notifications := List.map (fun (n : notification) -> { n with unread = `Read }) !notifications;
          Ok (respond "All notifications marked as read"));
    };
    {
      name = "list_discussion_categories";
      about = "List discussion categories with their id and name, for a repository or organisation.";
      access = Reads;
      fields = [ required "owner" `String "Repository owner"; optional "repo" `String "Repository name" ];
      run =
        (fun _ ->
          Ok
            (Wire.discussion_categories_to_json {
                categories = Derived.Foreign.taken (`List (List.map (fun name -> (Wire.discussion_category_to_json {
                     id = ("DIC_" ^ String.sub (Digest.to_hex (Digest.string name)) 0 8);
                     name = name;
                   } :> Yojson.Safe.t)) world.categories));
                page_info = {
                  has_next_page = false;
                  has_previous_page = false;
                  start_cursor = "";
                  end_cursor = "";
                };
                total_count = (List.length world.categories);
              } :> Yojson.Safe.t));
    };
    {
      name = "list_discussions";
      about = "List discussions for a repository or organisation.";
      access = Reads;
      fields =
        [
          required "owner" `String "Repository owner"; optional "repo" `String "Repository name"; optional "category" `String "Filter by discussion category ID";
          optional "orderBy" `String "Order discussions by field"; optional "direction" `String "Order direction"; optional "perPage" `Integer "Results per page"; optional "after" `String "Cursor";
        ];
      run =
        (fun arguments ->
          let category = text arguments "category" in
          let kept =
            List.filter
              (fun (d : discussion) -> Option.fold ~none:true ~some:(fun c -> c = d.category || c = "DIC_" ^ String.sub (Digest.to_hex (Digest.string d.category)) 0 8) category)
              !discussions
          in
          Ok
            (Wire.discussions_to_json {
                discussions = Derived.Foreign.taken (`List
                     (List.map
                        (fun (d : discussion) ->
                          let updated = List.fold_left (fun at (a : answer) -> List.fold_left (fun at (c : comment) -> max at c.at) (max at a.said.at) a.replies) d.created d.answers in
                          (Wire.discussion_row_to_json {
                              number = d.number;
                              title = d.title;
                              html_url = (Printf.sprintf "%s/discussions/%d" site d.number);
                              created_at = d.created;
                              updated_at = updated;
                              author = d.author;
                              category = d.category;
                            } :> Yojson.Safe.t))
                        kept));
                page_info = {
                  has_next_page = false;
                  has_previous_page = false;
                  start_cursor = "";
                  end_cursor = "";
                };
                total_count = (List.length kept);
              } :> Yojson.Safe.t));
    };
    {
      name = "get_discussion";
      about = "Get a specific discussion by ID.";
      access = Reads;
      fields = [ required "owner" `String "Repository owner"; required "repo" `String "Repository name"; required "discussionNumber" `Integer "Discussion number" ];
      run =
        (fun arguments ->
          let* () = repository arguments in
          let* n = required_number arguments "discussionNumber" in
          Option.to_result ~none:(missing "discussion" (Tool.Numbered n))
            (Option.map
               (fun (d : discussion) ->
                 (Wire.discussion_to_json {
                     number = d.number;
                     title = d.title;
                     body = d.body;
                     html_url = (Printf.sprintf "%s/discussions/%d" site d.number);
                     closed = false;
                     is_answered = (List.exists (fun (a : answer) -> a.chosen = `Answer) d.answers);
                     created_at = d.created;
                     category = {
                       name = d.category;
                     };
                     author = d.author;
                   } :> Yojson.Safe.t))
               (List.find_opt (fun (d : discussion) -> d.number = n) !discussions)));
    };
    {
      name = "get_discussion_comments";
      about = "Get comments from a discussion.";
      access = Reads;
      fields =
        [
          required "owner" `String "Repository owner"; required "repo" `String "Repository name"; required "discussionNumber" `Integer "Discussion number";
          optional "includeReplies" `Boolean "Include each top-level comment's replies"; optional "perPage" `Integer "Results per page"; optional "after" `String "Cursor";
        ];
      run =
        (fun arguments ->
          let* () = repository arguments in
          let* n = required_number arguments "discussionNumber" in
          let replies = flag arguments "includeReplies" ~set:true ~unset:false in
          let node (c : comment) = "DC_kwDO" ^ string_of_int c.id in
          Option.to_result ~none:(missing "discussion" (Tool.Numbered n))
            (Option.map
               (fun (d : discussion) ->
                 (Wire.discussion_comments_to_json {
                     comments = Derived.Foreign.taken (`List
                         (List.map
                            (fun (a : answer) ->
                              let replies =
                                if replies then
                                  Some (List.map (fun (c : comment) : Wire.discussion_reply -> { id = node c; body = c.body; author = c.author; created_at = c.at }) a.replies)
                                else None
                              in
                              (Wire.discussion_answer_to_json
                                 { id = node a.said; body = a.said.body; is_answer = (a.chosen = `Answer); author = a.said.author;
                                   created_at = a.said.at; reply_total_count = List.length a.replies; replies }
                                :> Yojson.Safe.t))
                            d.answers));
                     page_info = {
                       has_next_page = false;
                       has_previous_page = false;
                       start_cursor = "";
                       end_cursor = "";
                     };
                     total_count = (List.length d.answers);
                   } :> Yojson.Safe.t))
               (List.find_opt (fun (d : discussion) -> d.number = n) !discussions)));
    };
    {
      name = "discussion_comment_write";
      about = "Add, reply to, update or delete a discussion comment, or mark one as the answer.";
      access = Changes;
      fields =
        [
          required "method" (`Choice [ "add"; "reply"; "update"; "delete"; "mark_answer"; "unmark_answer" ]) "Write operation to perform on a discussion comment";
          optional "owner" `String "Repository owner"; optional "repo" `String "Repository name"; optional "discussionNumber" `Integer "Discussion number";
          optional "body" `String "Comment content"; optional "commentNodeID" `String "The Node ID of the discussion comment";
        ];
      run =
        (fun arguments ->
          let* meth = given arguments "method" in
          let node (c : comment) = "DC_kwDO" ^ string_of_int c.id in
          match meth with
          | "add" ->
              let* () = repository arguments in
              let* n = required_number arguments "discussionNumber" in
              let* body = given arguments "body" in
              let* d = Option.to_result ~none:(missing "discussion" (Tool.Numbered n)) (List.find_opt (fun (d : discussion) -> d.number = n) !discussions) in
              let c = new_comment world.me body in
              discussions := List.map (fun (x : discussion) -> if x.number = d.number then { x with answers = x.answers @ [ { said = c; chosen = `Reply; replies = [] } ] } else x) !discussions;
              Ok (Wire.comment_link_to_json {
                  id = (node c);
                  url = (Printf.sprintf "%s/discussions/%d#discussioncomment-%d" site n c.id);
                } :> Yojson.Safe.t)
          | "reply" ->
              let* parent = given arguments "commentNodeID" in
              let* body = given arguments "body" in
              let c = new_comment world.me body in
              if List.exists (fun (d : discussion) -> List.exists (fun (a : answer) -> node a.said = parent) d.answers) !discussions then begin
                discussions :=
                  List.map (fun (d : discussion) -> { d with answers = List.map (fun (a : answer) -> if node a.said = parent then { a with replies = a.replies @ [ c ] } else a) d.answers }) !discussions;
                Ok (Wire.comment_node_to_json {
                    id = (node c);
                  } :> Yojson.Safe.t)
              end
              else Error (missing "discussion comment" (Tool.Named parent))
          | ("mark_answer" | "unmark_answer") as chosen ->
              let* target = given arguments "commentNodeID" in
              discussions :=
                List.map
                  (fun (d : discussion) ->
                    { d with answers = List.map (fun (a : answer) -> if node a.said = target then { a with chosen = (if chosen = "mark_answer" then `Answer else `Reply) } else a) d.answers })
                  !discussions;
              Ok (respond "discussion answer updated")
          | other -> Error (failure "unknown_method" (Tool.Named other) ("Unknown method " ^ other)));
    };
    {
      name = "projects_list";
      about = "List GitHub Projects resources: projects, a project's fields, items, views or status updates.";
      access = Reads;
      fields =
        [
          required "method" (`Choice [ "list_projects"; "list_project_fields"; "list_project_items"; "list_project_views"; "list_project_status_updates" ]) "The action to perform";
          required "owner" `String "The owner (user or organization login)"; optional "owner_type" `String "user or org"; optional "project_number" `Integer "The project's number";
          optional "query" `String "Filter/query string"; optional "fields" `Strings "Field IDs to include"; optional "field_names" `Strings "Field names to include";
          optional "perPage" `Integer "Results per page"; optional "after" `String "Forward pagination cursor";
        ];
      run =
        (fun arguments ->
          let* meth = given arguments "method" in
          let* owner = given arguments "owner" in
          let project = world.project in
          let page_info = (Wire.page_cursors_to_json {
              has_next_page = false;
              has_previous_page = false;
              next_cursor = "";
              prev_cursor = "";
            } :> Yojson.Safe.t) in
          if String.lowercase_ascii owner <> String.lowercase_ascii owner_name then Error (missing "owner" (Tool.Named owner))
          else
            match meth with
            | "list_projects" ->
                Ok
                  (Wire.projects_to_json {
                      method_ = meth;
                      projects = Derived.Foreign.taken (`List
                           [
                             (Wire.project_to_json {
                                 id = 7701;
                                 node_id = "PVT_kwDO7701";
                                 title = project.title;
                                 short_description = project.about;
                                 number = project.number;
                                 public = true;
                                 owner_type = "org";
                                 owner = Derived.Foreign.taken (user owner_name);
                                 created_at = "2026-10-25T09:00:00Z";
                                 updated_at = "2026-11-18T09:52:00Z";
                               } :> Yojson.Safe.t);
                           ]);
                      page_info = Derived.Foreign.taken (page_info);
                    } :> Yojson.Safe.t)
            | "list_project_fields" ->
                let select id name options = (Wire.select_field_to_json {
                    id = id;
                    name = name;
                    data_type = "single_select";
                    options = Derived.Foreign.taken (`List (List.map option_json options));
                  } :> Yojson.Safe.t) in
                Ok (Wire.project_fields_to_json {
                    method_ = meth;
                    fields = Derived.Foreign.taken (`List [ (Wire.title_field_to_json {
                    id = 101;
                    name = "Title";
                    data_type = "title";
                  } :> Yojson.Safe.t); select 102 "Status" project.statuses; select 103 "Priority" project.priorities ]);
                    page_info = Derived.Foreign.taken (page_info);
                  } :> Yojson.Safe.t)
            | "list_project_items" ->
                let* n = required_number arguments "project_number" in
                if n <> project.number then Error (missing "project" (Tool.Numbered n))
                else Ok (Wire.project_items_to_json {
                    method_ = meth;
                    items = Derived.Foreign.taken (`List (List.filter_map card_json !cards));
                    page_info = Derived.Foreign.taken (page_info);
                  } :> Yojson.Safe.t)
            | "list_project_views" ->
                Ok (Wire.project_views_to_json {
                    method_ = meth;
                    views = Derived.Foreign.taken (`List [ (Wire.project_view_to_json {
                    id = "PVTV_board";
                    number = 1;
                    name = "Board";
                    layout = "BOARD_LAYOUT";
                    filter = "";
                    visible_fields = Derived.Foreign.taken (`List [ `Int 101; `Int 102; `Int 103 ]);
                  } :> Yojson.Safe.t) ]);
                    page_info = Derived.Foreign.taken (page_info);
                  } :> Yojson.Safe.t)
            | "list_project_status_updates" -> Ok (Wire.project_updates_to_json {
                method_ = meth;
                status_updates = Derived.Foreign.taken (`List []);
                page_info = Derived.Foreign.taken (page_info);
              } :> Yojson.Safe.t)
            | other -> Error (failure "unknown_method" (Tool.Named other) ("Unknown method " ^ other)));
    };
    {
      name = "projects_write";
      about = "Manage GitHub Projects: update a project item's field, add or delete items.";
      access = Changes;
      fields =
        [
          required "method" (`Choice [ "update_project_item"; "add_project_item"; "delete_project_item" ]) "The method to execute";
          required "owner" `String "The project owner"; optional "owner_type" `String "user or org"; optional "project_number" `Integer "The project's number";
          optional "item_id" `Integer "The project item ID"; optional "updated_field" `Object "The field/value to apply, {\"name\": \"Status\", \"value\": ...}";
          optional "item_type" `String "issue or pull_request"; optional "issue_number" `Integer "The issue number"; optional "pull_request_number" `Integer "The pull request number";
          optional "item_owner" `String "The owner of the item's repository"; optional "item_repo" `String "The item's repository";
        ];
      run =
        (fun arguments ->
          let* meth = given arguments "method" in
          match meth with
          | "update_project_item" ->
              let* item = required_number arguments "item_id" in
              let field = Option.value ~default:`Null (By_fields.field arguments "updated_field") in
              let name = Option.value ~default:"" (text field "name") in
              let value = match By_fields.field field "value" with Some (`String value) -> Some value | Some value -> text value "name" | None -> None in
              let* value = Option.to_result ~none:(failure "missing_argument" (Tool.Named "updated_field") "updated_field needs a value") value in
              let* card = Option.to_result ~none:(missing "project item" (Tool.Numbered item)) (List.find_opt (fun (c : card) -> c.item = item) !cards) in
              let updated =
                match String.lowercase_ascii name with
                | "status" when List.mem value world.project.statuses -> Ok { card with status = value }
                | "priority" when List.mem value world.project.priorities -> Ok { card with priority = value }
                | _ -> Error (failure "invalid_field_value" (Tool.Described (Wire.invalid_option_to_json {
                    field = name;
                    value = value;
                  })) "No such field option")
              in
              let* updated = updated in
              cards := List.map (fun (c : card) -> if c.item = item then updated else c) !cards;
              Option.to_result ~none:(missing "project item" (Tool.Numbered item)) (card_json updated)
          | "add_project_item" ->
              let content =
                match (number_of arguments "issue_number", number_of arguments "pull_request_number") with
                | Some n, _ -> Ok (Issue n)
                | None, Some n -> Ok (Pull n)
                | None, None -> Error (failure "missing_argument" (Tool.Named "issue_number") "Missing issue_number or pull_request_number")
              in
              let* content = content in
              let card = { item = 30000 + next (); content; status = List.hd world.project.statuses; priority = List.nth world.project.priorities (List.length world.project.priorities - 1) } in
              cards := !cards @ [ card ];
              Option.to_result ~none:(missing "item" Tool.Nothing) (card_json card)
          | "delete_project_item" ->
              let* item = required_number arguments "item_id" in
              cards := List.filter (fun (c : card) -> c.item <> item) !cards;
              Ok (respond "project item deleted")
          | other -> Error (failure "unknown_method" (Tool.Named other) ("Unknown method " ^ other)));
    };
  ]

let servers ~root (world : World.t) = [ ("github", fun () -> tools ~root world.World.github) ]
