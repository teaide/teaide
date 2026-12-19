open Jsonkit.Primitives

(** What GitHub answers, field for field as the official GitHub MCP server writes it. *)
module Wire = struct
  (** Whether an account is a person or an app. *)
  type kind = Person [@name "User"] | Bot [@name "Bot"] [@@deriving to_json] [@@compact_variants]

  type profile_details = { name : string; company : string } [@@deriving to_json]

  type user = {
    login : string;
    type_ : kind; [@key "type"]
    id : int;
    profile_url : string;
    avatar_url : string;
    details : profile_details option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type repo_ref = { id : int; name : string; full_name : string; private_ : bool; [@key "private"] html_url : string } [@@deriving to_json]

  (** How an author stands to the repository. *)
  type association = Owner [@name "OWNER"] | Member [@name "MEMBER"] | Outsider [@name "NONE"] [@@deriving to_json] [@@compact_variants]

  type issue_comment = {
    id : int;
    body : string;
    html_url : string;
    user : user;
    author_association : association;
    created_at : string;
    updated_at : string;
  }
  [@@deriving to_json]

  type branch_repo = { full_name : string; description : string } [@@deriving to_json]

  (** What an entry of a directory listing is. *)
  type entry_kind = Directory [@name "dir"] | Document [@name "file"] [@@deriving to_json] [@@compact_variants]

  type tree_entry = { type_ : entry_kind; [@key "type"] name : string; path : string; sha : string; size : int; html_url : string }
  [@@deriving to_json]

  type commit_identity = { name : string; email : string; date : string } [@@deriving to_json]
  type commit_detail = { message : string; author : commit_identity; committer : commit_identity } [@@deriving to_json]

  (** Where a run, job or step stands. *)
  type status = Waiting [@name "queued"] | Running [@name "in_progress"] | Done [@name "completed"] [@@deriving to_json] [@@compact_variants]

  (** How a finished run, job or step ended. *)
  type conclusion = Succeeded [@name "success"] | Failed [@name "failure"] | Stopped [@name "cancelled"] | Passed_over [@name "skipped"]
  [@@deriving to_json] [@@compact_variants]

  type job_step = {
    name : string;
    status : status;
    conclusion : conclusion option;
    number : int;
    started_at : string option; [@option] [@drop_default]
    completed_at : string option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type job = {
    id : int;
    run_id : int;
    name : string;
    workflow_name : string option;
    status : status;
    conclusion : conclusion option;
    head_branch : string option;
    head_sha : string option;
    html_url : string;
    run_attempt : int;
    runner_name : string;
    labels : string list;
    steps : job_step list;
    created_at : string option;
    started_at : string;
    completed_at : string option;
  }
  [@@deriving to_json]

  type head_commit = { message : string } [@@deriving to_json]
  type 'item search_results = { total_count : int; incomplete_results : bool; items : 'item list } [@@deriving to_json]

  (** The side of a diff a review comment sits on. *)
  type side = Before [@name "LEFT"] | After [@name "RIGHT"] [@@deriving json, jsonschema] [@@compact_variants]

  type thread_comment = {
    body : string;
    path : string;
    line : int;
    original_line : int;
    side : side;
    author : string;
    created_at : string;
    updated_at : string;
    html_url : string;
  }
  [@@deriving to_json]

  type review_thread = {
    id : string;
    is_resolved : bool;
    is_outdated : bool;
    is_collapsed : bool;
    comments : thread_comment list;
    total_count : int;
  }
  [@@deriving to_json]

  (** What a review said. *)
  type review_state = Approval [@name "APPROVED"] | Change_request [@name "CHANGES_REQUESTED"] | Comment_only [@name "COMMENTED"]
  [@@deriving to_json] [@@compact_variants]

  type pull_review = {
    id : int;
    state : review_state;
    body : string;
    html_url : string;
    user : user;
    commit_id : string;
    submitted_at : string;
    author_association : association;
  }
  [@@deriving to_json]

  type check_app = { slug : string; name : string } [@@deriving to_json]

  (** What a notification or a project item is about. *)
  type subject_kind =
    | Issue_subject [@name "Issue"]
    | Pull_subject [@name "PullRequest"]
    | Suite_subject [@name "CheckSuite"]
    | Release_subject [@name "Release"]
    | Discussion_subject [@name "Discussion"]
  [@@deriving to_json] [@@compact_variants]

  type notification_subject = { title : string; type_ : subject_kind; [@key "type"] url : string } [@@deriving to_json]
  type field_option = { id : string; name : string; color : string } [@@deriving to_json]

  (** The kind of a project's field. *)
  type field_kind = Title_field [@name "title"] | Single_select [@name "single_select"] [@@deriving to_json] [@@compact_variants]

  (** Where an issue or a pull request stands, in GraphQL's words. *)
  type graph_state = Graph_open [@name "OPEN"] | Graph_closed [@name "CLOSED"] | Graph_merged [@name "MERGED"] [@@deriving to_json] [@@compact_variants]

  type subject = {
    number : int;
    title : string;
    state : graph_state;
    html_url : string;
    repository : string;
    author : string;
    assignees : string list;
    labels : string list;
    draft : bool option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type card_title_field = { id : int; name : string; data_type : field_kind; value : string } [@@deriving to_json]
  type card_select_field = { id : int; name : string; data_type : field_kind; value : field_option } [@@deriving to_json]

  type project_card = {
    id : int;
    node_id : string;
    content_type : subject_kind;
    content : subject;
    fields : card_title_field * card_select_field * card_select_field;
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
    topics : string list;
    private_ : bool; [@key "private"]
    fork : bool;
    archived : bool;
    default_branch : string;
  }
  [@@deriving to_json]

  type file_resource = { uri : string; mime_type : string; [@key "mimeType"] text : string } [@@deriving to_json]
  type file_content = { text : string; resources : file_resource list } [@@deriving to_json]

  (** What git keeps at a path of a tree. *)
  type object_kind = Blob [@name "blob"] | Tree [@name "tree"] | Submodule [@name "commit"] [@@deriving to_json] [@@compact_variants]

  type repository_tree_entry = {
    path : string;
    kind : object_kind; [@key "type"]
    mode : string;
    sha : string;
    url : string;
    size : int option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type tree = {
    sha : string;
    truncated : bool;
    tree : repository_tree_entry list;
    tree_sha : string;
    owner : string;
    repo : string;
    recursive : bool;
    count : int;
  }
  [@@deriving to_json]

  type branch = { name : string; sha : string; protected : bool } [@@deriving to_json]
  type tag = { name : string; sha : string } [@@deriving to_json]

  (** What a change does to a file. *)
  type file_status = Added_file [@name "added"] | Modified_file [@name "modified"] | Removed_file [@name "removed"] | Renamed_file [@name "renamed"]
  [@@deriving to_json] [@@compact_variants]

  type commit_file = { filename : string; status : file_status } [@@deriving to_json]

  type page_endpoints = {
    has_next_page : bool; [@key "hasNextPage"]
    has_previous_page : bool; [@key "hasPreviousPage"]
    start_cursor : string; [@key "startCursor"]
    end_cursor : string; [@key "endCursor"]
  }
  [@@deriving to_json]

  type issue_reference = { number : int; title : string; state : graph_state; url : string; repository : string } [@@deriving to_json]
  type references = { total_count : int; references : issue_reference list } [@@deriving to_json]
  type 'label labels = { labels : 'label list; total_count : int [@key "totalCount"] } [@@deriving to_json]
  type label = { name : string; color : string; description : string } [@@deriving to_json]
  type created_issue = { id : string; url : string; number : int } [@@deriving to_json]
  type comment_link = { id : string; url : string } [@@deriving to_json]
  type label_node = { id : string; name : string; color : string; description : string } [@@deriving to_json]
  type collaborator = { login : string; id : int; role_name : string } [@@deriving to_json]

  (** The combined state of a commit's statuses. *)
  type commit_state = Status_success [@name "success"] | Status_pending [@name "pending"] [@@deriving to_json] [@@compact_variants]

  type pull_status = {
    state : commit_state;
    context : string;
    description : string;
    target_url : string;
    created_at : string;
    updated_at : string;
  }
  [@@deriving to_json]

  type pull_statuses = { state : commit_state; sha : string; total_count : int; statuses : pull_status list } [@@deriving to_json]

  type check_run = {
    id : int;
    name : string;
    status : status;
    conclusion : conclusion option;
    html_url : string;
    started_at : string;
    completed_at : string option;
    details_url : string option; [@option] [@drop_default]
    app : check_app;
  }
  [@@deriving to_json]

  type check_runs = { total_count : int; check_runs : check_run list } [@@deriving to_json]
  type review_comment_link = { id : int; url : string } [@@deriving to_json]
  type merged_pull = { sha : string; merged : bool; message : string } [@@deriving to_json]

  (** Whether a pull request can be merged now. *)
  type mergeable = Unready [@name "draft"] | Unknown [@name "unknown"] | Clean [@name "clean"] | Blocked [@name "blocked"]
  [@@deriving to_json] [@@compact_variants]

  type unmergeable = { pull_number : int; [@key "pullNumber"] mergeable_state : mergeable } [@@deriving to_json]
  type matched_term = { text : string } [@@deriving to_json]
  type matched_fragment = { fragment : string; matches : matched_term list } [@@deriving to_json]

  type code_match = { name : string; path : string; sha : string; repository : string; text_matches : matched_fragment list }
  [@@deriving to_json]

  (** Whether a workflow runs. *)
  type workflow_state = Active [@name "active"] [@@deriving to_json] [@@compact_variants]

  type workflow_details = {
    id : int;
    name : string;
    path : string;
    state : workflow_state;
    html_url : string;
    created_at : string;
    updated_at : string;
  }
  [@@deriving to_json]

  type workflows = { total_count : int; workflows : workflow_details list } [@@deriving to_json]

  type run = {
    id : int;
    name : string option;
    display_title : string;
    workflow_id : int;
    run_number : int;
    run_attempt : int;
    event : string;
    status : status;
    conclusion : conclusion option;
    head_branch : string;
    head_sha : string;
    head_commit : head_commit;
    path : string option;
    html_url : string;
    pull_requests : int list;
    actor : user;
    triggering_actor : user;
    created_at : string;
    updated_at : string;
    run_started_at : string;
  }
  [@@deriving to_json]

  type workflow_runs = { total_count : int; workflow_runs : run list } [@@deriving to_json]
  type jobs = { total_count : int; jobs : job list } [@@deriving to_json]
  type artifact_run = { id : int; head_branch : string; head_sha : string } [@@deriving to_json]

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

  type artifacts = { total_count : int; artifacts : artifact list } [@@deriving to_json]
  type workflow = { id : int; name : string; path : string; state : workflow_state } [@@deriving to_json]
  type runner_cost = { total_ms : int; jobs : int } [@@deriving to_json]
  type runner_costs = { ubuntu : runner_cost [@key "UBUNTU"] } [@@deriving to_json]
  type run_cost = { billable : runner_costs; run_duration_ms : int } [@@deriving to_json]
  type artifact_url = { artifact_id : int; download_url : string; message : string; note : string } [@@deriving to_json]
  type run_logs = { logs_url : string; message : string } [@@deriving to_json]

  (** That a request to act on a run was taken. *)
  type acceptance = Accepted [@name "accepted"] [@@deriving to_json] [@@compact_variants]

  type run_accepted = { message : string; run_id : int; status : acceptance; status_code : int } [@@deriving to_json]
  type run_queued = { message : string; workflow_id : string; ref_ : string; [@key "ref"] status : status; status_code : int } [@@deriving to_json]

  type job_log_content = { job_id : int; job_name : string; logs_content : string; message : string; original_length : int } [@@deriving to_json]
  type job_log_url = { job_id : int; job_name : string; logs_url : string; message : string; note : string } [@@deriving to_json]
  type log_format = { content : bool; urls : bool } [@@deriving to_json]

  type 'log failed_jobs = { failed_jobs : int; logs : 'log list; message : string; run_id : int; total_jobs : int; return_format : log_format }
  [@@deriving to_json]

  type discussion_category = { id : string; name : string } [@@deriving to_json]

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

  type category_name = { name : string } [@@deriving to_json]
  type discussion_reply = { id : string; body : string; author : string; created_at : string } [@@deriving to_json]
  type comment_node = { id : string } [@@deriving to_json]

  type page_cursors = {
    has_next_page : bool; [@key "hasNextPage"]
    has_previous_page : bool; [@key "hasPreviousPage"]
    next_cursor : string; [@key "nextCursor"]
    prev_cursor : string; [@key "prevCursor"]
  }
  [@@deriving to_json]

  (** What projects_list lists. *)
  type project_reading =
    | List_projects [@name "list_projects"]
    | List_project_fields [@name "list_project_fields"]
    | List_project_items [@name "list_project_items"]
    | List_project_views [@name "list_project_views"]
    | List_project_status_updates [@name "list_project_status_updates"]
  [@@deriving json, jsonschema] [@@compact_variants]

  (** Who owns a project. *)
  type owner_kind = Organization [@name "org"] [@@deriving to_json] [@@compact_variants]

  type project = {
    id : int;
    node_id : string;
    title : string;
    short_description : string;
    number : int;
    public : bool;
    owner_type : owner_kind;
    owner : user;
    created_at : string;
    updated_at : string;
  }
  [@@deriving to_json]

  type projects = { method_ : project_reading; [@key "method"] projects : project list; page_info : page_cursors [@key "pageInfo"] }
  [@@deriving to_json]

  type title_field = { id : int; name : string; data_type : field_kind } [@@deriving to_json]
  type select_field = { id : int; name : string; data_type : field_kind; options : field_option list } [@@deriving to_json]

  type project_fields = {
    method_ : project_reading; [@key "method"]
    fields : title_field * select_field * select_field;
    page_info : page_cursors; [@key "pageInfo"]
  }
  [@@deriving to_json]

  type project_items = { method_ : project_reading; [@key "method"] items : project_card list; page_info : page_cursors [@key "pageInfo"] }
  [@@deriving to_json]

  (** How a project view lays its items out. *)
  type layout = Board [@name "BOARD_LAYOUT"] [@@deriving to_json] [@@compact_variants]

  type project_view = { id : string; number : int; name : string; layout : layout; filter : string; visible_fields : int list } [@@deriving to_json]

  type project_views = { method_ : project_reading; [@key "method"] views : project_view list; page_info : page_cursors [@key "pageInfo"] }
  [@@deriving to_json]

  type project_updates = {
    method_ : project_reading; [@key "method"]
    status_updates : unit list;  (** The demo project has none. *)
    page_info : page_cursors; [@key "pageInfo"]
  }
  [@@deriving to_json]

  type invalid_option = { field : string; value : string } [@@deriving to_json]
  type branch_ref = { ref_ : string; [@key "ref"] sha : string; repo : branch_repo } [@@deriving to_json]

  type commit = {
    sha : string;
    html_url : string;
    commit : commit_detail;
    author : user option;
    committer : user option;
    files : commit_file list option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type notification = {
    id : string;
    repository : repo_ref;
    subject : notification_subject;
    reason : string;
    unread : bool;
    updated_at : string;
    last_read_at : string option;
  }
  [@@deriving to_json]

  type pull_commit = { sha : string; html_url : string; message : string; author : commit_identity } [@@deriving to_json]

  type review_page = {
    review_threads : review_thread list;
    total_count : int; [@key "totalCount"]
    page_info : page_endpoints; [@key "pageInfo"]
  }
  [@@deriving to_json]

  type discussion_categories = {
    categories : discussion_category list;
    page_info : page_endpoints; [@key "pageInfo"]
    total_count : int; [@key "totalCount"]
  }
  [@@deriving to_json]

  type discussions = {
    discussions : discussion_row list;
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

  type discussion_comments = {
    comments : discussion_answer list;
    page_info : page_endpoints; [@key "pageInfo"]
    total_count : int; [@key "totalCount"]
  }
  [@@deriving to_json]

  (** Where an issue or a pull request stands, in REST's words. *)
  type state = Opened [@name "open"] | Closed [@name "closed"] [@@deriving to_json] [@@compact_variants]

  (** Why an issue was closed. *)
  type state_reason = Finished [@name "completed"] | Not_planned [@name "not_planned"] [@@deriving to_json] [@@compact_variants]

  type issue = {
    number : int;
    title : string;
    body : string;
    state : state;
    state_reason : state_reason option; [@option] [@drop_default]
    closed_at : string option; [@option] [@drop_default]
    closed_by : string option; [@option] [@drop_default]
    draft : bool option; [@option] [@drop_default]
    html_url : string;
    user : user;
    author_association : association option; [@option] [@drop_default]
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

  type issue_page = {
    issues : issue list;
    total_count : int; [@key "totalCount"]
    page_info : page_endpoints; [@key "pageInfo"]
  }
  [@@deriving to_json]

  type pull = {
    number : int;
    title : string;
    body : string;
    state : state;
    draft : bool;
    merged : bool;
    mergeable_state : mergeable;
    html_url : string;
    user : user;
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
    status : file_status;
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
    author : user;
    published_at : string option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type response = {
    message : string;
    state : review_state option; [@option] [@drop_default]
    user : user option; [@option] [@drop_default]
    thread_id : string option; [@key "threadId"] [@option] [@drop_default]
  }
  [@@deriving to_json]
end

(** A resource a model names by its id, which may come as a number, or by its file name. *)
module Resource = struct
  type t = Resource of string

  let of_json json = match string_of_json json with named -> Resource named | exception Jsonkit.Of_json_error _ -> Resource (string_of_int (int_of_json json))
  let t_jsonschema = Derived.alternatives [ string_jsonschema; int_jsonschema ]
end

(** The option a project item's field is set to: its name, alone or as the option object. *)
module Chosen = struct
  type named = { name : string } [@@deriving of_json, jsonschema]
  type t = Chosen of string

  let of_json json =
    match string_of_json json with chosen -> Chosen chosen | exception Jsonkit.Of_json_error _ -> Chosen (named_of_json json).name

  let t_jsonschema = Derived.alternatives [ string_jsonschema; named_jsonschema ]
end

(** The issues list_issues keeps by their state. *)
type issue_filter = Only_open [@name "OPEN"] | Only_closed [@name "CLOSED"] | Every_issue [@name "ALL"] [@@deriving of_json, jsonschema] [@@compact_variants]

let issue_filter_of_json json = issue_filter_of_json (string_to_json (String.uppercase_ascii (string_of_json json)))

type searched_repositories = {
  query : string; [@description "Repository search query, e.g. 'repo:owner/name' or 'topic:react'"]
  sort : string option; [@option] [@description "Sort field"]
  order : string option; [@option] [@description "Sort order"]
  page : Derived.Number.t option; [@option] [@description "Page number"]
  per_page : Derived.Number.t option; [@key "perPage"] [@option] [@description "Results per page"]
  minimal_output : Derived.Flag.t option; [@option] [@description "Return minimal repository information"]
}
[@@deriving of_json, jsonschema]

type file_wanted = {
  owner : string; [@description "Repository owner"]
  repo : string; [@description "Repository name"]
  path : string option; [@option] [@description "Path to file/directory"]
  ref_ : string option; [@key "ref"] [@option] [@description "Accepts optional git refs such as refs/tags/{tag}, refs/heads/{branch} or refs/pull/{pr_number}/head"]
  sha : string option; [@option] [@description "Accepts optional commit SHA"]
}
[@@deriving of_json, jsonschema]

type tree_wanted = {
  owner : string; [@description "Repository owner"]
  repo : string; [@description "Repository name"]
  tree_sha : string option; [@option] [@description "The SHA1 value or ref (branch or tag) name of the tree"]
  recursive : Derived.Flag.t option; [@option] [@description "Return the objects or subtrees referenced by the tree"]
  path_filter : string option; [@option] [@description "Optional path prefix to filter the tree results"]
}
[@@deriving of_json, jsonschema]

type paged = {
  owner : string; [@description "Repository owner"]
  repo : string; [@description "Repository name"]
  page : Derived.Number.t option; [@option] [@description "Page number"]
  per_page : Derived.Number.t option; [@key "perPage"] [@option] [@description "Results per page"]
}
[@@deriving of_json, jsonschema]

type commits_wanted = {
  owner : string; [@description "Repository owner"]
  repo : string; [@description "Repository name"]
  sha : string option; [@option] [@description "Commit SHA, branch or tag name"]
  path : string option; [@option] [@description "Only commits containing this file path"]
  author : string option; [@option] [@description "Author username"]
  page : Derived.Number.t option; [@option] [@description "Page number"]
  per_page : Derived.Number.t option; [@key "perPage"] [@option] [@description "Results per page"]
}
[@@deriving of_json, jsonschema]

(** How much of a commit get_commit tells. *)
type detail = No_detail [@name "none"] | Stats [@name "stats"] | Patch [@name "patch"] [@@deriving of_json, jsonschema] [@@compact_variants]

type commit_wanted = {
  owner : string; [@description "Repository owner"]
  repo : string; [@description "Repository name"]
  sha : string; [@description "Commit SHA, branch name, or tag name"]
  detail : detail option; [@option] [@description "none, stats or patch"]
}
[@@deriving of_json, jsonschema]

type in_repository = { owner : string; [@description "Repository owner"] repo : string [@description "Repository name"] } [@@deriving of_json, jsonschema]

type tagged = {
  owner : string; [@description "Repository owner"]
  repo : string; [@description "Repository name"]
  tag : string; [@description "Tag name (e.g., 'v1.0.0')"]
}
[@@deriving of_json, jsonschema]

type issues_wanted = {
  owner : string; [@description "Repository owner"]
  repo : string; [@description "Repository name"]
  state : issue_filter option; [@option] [@description "Filter by state: OPEN or CLOSED"]
  labels : string list option; [@option] [@description "Filter by labels"]
  order_by : string option; [@key "orderBy"] [@option] [@description "Order issues by field"]
  direction : string option; [@option] [@description "Order direction"]
  since : string option; [@option] [@description "Filter by date (ISO 8601 timestamp)"]
  per_page : Derived.Number.t option; [@key "perPage"] [@option] [@description "Results per page"]
  after : string option; [@option] [@description "Cursor for pagination"]
}
[@@deriving of_json, jsonschema]

(** What issue_read reads. *)
type issue_reading =
  | Get [@name "get"]
  | Get_comments [@name "get_comments"]
  | Get_sub_issues [@name "get_sub_issues"]
  | Get_parent [@name "get_parent"]
  | Get_labels [@name "get_labels"]
[@@deriving of_json, jsonschema] [@@compact_variants]

type issue_read = {
  owner : string; [@description "The owner of the repository"]
  repo : string; [@description "The name of the repository"]
  method_ : issue_reading; [@key "method"] [@description "The read operation to perform on a single issue"]
  issue_number : Derived.Number.t; [@description "The number of the issue"]
  page : Derived.Number.t option; [@option] [@description "Page number"]
  per_page : Derived.Number.t option; [@key "perPage"] [@option] [@description "Results per page"]
}
[@@deriving of_json, jsonschema]

(** What issue_write does. *)
type issue_writing = Create [@name "create"] | Update [@name "update"] [@@deriving of_json, jsonschema] [@@compact_variants]

(** The state an issue or a pull request is set to. *)
type set_state = Set_open [@name "open"] | Set_closed [@name "closed"] [@@deriving of_json, jsonschema] [@@compact_variants]

(** Why an issue is closed. *)
type closing_reason = Completed_reason [@name "completed"] | Not_planned_reason [@name "not_planned"] | Duplicate_reason [@name "duplicate"]
[@@deriving of_json, jsonschema] [@@compact_variants]

type issue_write = {
  owner : string; [@description "Repository owner"]
  repo : string; [@description "Repository name"]
  method_ : issue_writing; [@key "method"] [@description "Write operation to perform on a single issue"]
  issue_number : Derived.Number.t option; [@option] [@description "Issue number to update"]
  title : string option; [@option] [@description "Issue title"]
  body : string option; [@option] [@description "Issue body content"]
  labels : string list option; [@option] [@description "Labels to apply to this issue"]
  assignees : string list option; [@option] [@description "Usernames to assign to this issue"]
  milestone : Derived.Number.t option; [@option] [@description "Milestone number"]
  state : set_state option; [@option] [@description "New state"]
  state_reason : closing_reason option; [@option] [@description "Reason for the state change"]
}
[@@deriving of_json, jsonschema]

type issue_comment = {
  owner : string; [@description "Repository owner"]
  repo : string; [@description "Repository name"]
  issue_number : Derived.Number.t; [@description "Issue or pull request number to comment on"]
  body : string; [@description "Comment content"]
}
[@@deriving of_json, jsonschema]

type searched = {
  query : string; [@description "Search query using GitHub issues search syntax"]
  owner : string option; [@option] [@description "Optional repository owner"]
  repo : string option; [@option] [@description "Optional repository name"]
  sort : string option; [@option] [@description "Sort field"]
  order : string option; [@option] [@description "Sort order"]
  page : Derived.Number.t option; [@option] [@description "Page number"]
  per_page : Derived.Number.t option; [@key "perPage"] [@option] [@description "Results per page"]
}
[@@deriving of_json, jsonschema]

type labels_wanted = {
  owner : string; [@description "Repository owner"]
  repo : string; [@description "Repository name"]
  per_page : Derived.Number.t option; [@key "perPage"] [@option] [@description "Results per page"]
  after : string option; [@option] [@description "Cursor"]
}
[@@deriving of_json, jsonschema]

(** Which collaborators to list. *)
type affiliation = Outside [@name "outside"] | Direct [@name "direct"] | All_collaborators [@name "all"] [@@deriving of_json, jsonschema] [@@compact_variants]

type collaborators_wanted = {
  owner : string; [@description "Repository owner"]
  repo : string; [@description "Repository name"]
  affiliation : affiliation option; [@option] [@description "outside, direct or all"]
}
[@@deriving of_json, jsonschema]

(** Which pull requests to list. *)
type pull_filter = Open_pulls [@name "open"] | Closed_pulls [@name "closed"] | All_pulls [@name "all"] [@@deriving of_json, jsonschema] [@@compact_variants]

type pulls_wanted = {
  owner : string; [@description "Repository owner"]
  repo : string; [@description "Repository name"]
  state : pull_filter option; [@option] [@description "Filter by state"]
  head : string option; [@option] [@description "Filter by head user/org and branch"]
  base : string option; [@option] [@description "Filter by base branch"]
  sort : string option; [@option] [@description "Sort by"]
  direction : string option; [@option] [@description "Sort direction"]
  page : Derived.Number.t option; [@option] [@description "Page number"]
  per_page : Derived.Number.t option; [@key "perPage"] [@option] [@description "Results per page"]
}
[@@deriving of_json, jsonschema]

(** What pull_request_read reads. *)
type pull_reading =
  | Get_pull [@name "get"]
  | Get_diff [@name "get_diff"]
  | Get_status [@name "get_status"]
  | Get_files [@name "get_files"]
  | Get_commits [@name "get_commits"]
  | Get_review_comments [@name "get_review_comments"]
  | Get_reviews [@name "get_reviews"]
  | Get_pull_comments [@name "get_comments"]
  | Get_check_runs [@name "get_check_runs"]
[@@deriving of_json, jsonschema] [@@compact_variants]

type pull_read = {
  owner : string; [@description "Repository owner"]
  repo : string; [@description "Repository name"]
  method_ : pull_reading; [@key "method"] [@description "Action to specify what pull request data needs to be retrieved from GitHub"]
  pull_number : Derived.Number.t; [@key "pullNumber"] [@description "Pull request number"]
  page : Derived.Number.t option; [@option] [@description "Page number"]
  per_page : Derived.Number.t option; [@key "perPage"] [@option] [@description "Results per page"]
  after : string option; [@option] [@description "Cursor for get_review_comments"]
}
[@@deriving of_json, jsonschema]

(** What pull_request_review_write does. *)
type review_writing =
  | Create_review [@name "create"]
  | Submit_pending [@name "submit_pending"]
  | Delete_pending [@name "delete_pending"]
  | Resolve_thread [@name "resolve_thread"]
  | Unresolve_thread [@name "unresolve_thread"]
[@@deriving of_json, jsonschema] [@@compact_variants]

(** What a review says of a pull request. *)
type review_event = Approve [@name "APPROVE"] | Request_changes [@name "REQUEST_CHANGES"] | Comment [@name "COMMENT"]
[@@deriving of_json, jsonschema] [@@compact_variants]

type review_write = {
  owner : string; [@description "Repository owner"]
  repo : string; [@description "Repository name"]
  method_ : review_writing; [@key "method"] [@description "The write operation to perform on pull request review"]
  pull_number : Derived.Number.t; [@key "pullNumber"] [@description "Pull request number"]
  body : string option; [@option] [@description "Review comment text"]
  event : review_event option; [@option] [@description "Review action to perform"]
  commit_id : string option; [@key "commitID"] [@option] [@description "SHA of commit to review"]
  thread_id : string option; [@key "threadId"] [@option] [@description "The node ID of the review thread"]
}
[@@deriving of_json, jsonschema]

(** What a review comment is about. *)
type subject_type = File_subject [@name "FILE"] | Line_subject [@name "LINE"] [@@deriving of_json, jsonschema] [@@compact_variants]

type pending_comment = {
  owner : string; [@description "Repository owner"]
  repo : string; [@description "Repository name"]
  pull_number : Derived.Number.t; [@key "pullNumber"] [@description "Pull request number"]
  path : string; [@description "The relative path to the file that necessitates a comment"]
  body : string; [@description "The text of the review comment"]
  subject_type : subject_type; [@key "subjectType"] [@description "The level at which the comment is targeted"]
  line : Derived.Number.t option; [@option] [@description "The line of the blob in the pull request diff"]
  side : Wire.side option; [@option] [@description "The side of the diff to comment on"]
  start_line : Derived.Number.t option; [@key "startLine"] [@option] [@description "For multi-line comments, the first line"]
  start_side : Wire.side option; [@key "startSide"] [@option] [@description "For multi-line comments, the starting side"]
}
[@@deriving of_json, jsonschema]

type reply = {
  owner : string; [@description "Repository owner"]
  repo : string; [@description "Repository name"]
  comment_id : Derived.Number.t; [@key "commentId"] [@description "The numeric ID of the pull request review comment to reply to"]
  body : string; [@description "The text of the reply"]
  pull_number : Derived.Number.t option; [@key "pullNumber"] [@option] [@description "Pull request number"]
}
[@@deriving of_json, jsonschema]

(** How a pull request is merged. *)
type merge_method = Merge [@name "merge"] | Squash [@name "squash"] | Rebase [@name "rebase"] [@@deriving of_json, jsonschema] [@@compact_variants]

type merge = {
  owner : string; [@description "Repository owner"]
  repo : string; [@description "Repository name"]
  pull_number : Derived.Number.t; [@key "pullNumber"] [@description "Pull request number"]
  merge_method : merge_method option; [@option] [@description "Merge method"]
  commit_title : string option; [@option] [@description "Title for merge commit"]
  commit_message : string option; [@option] [@description "Extra detail for merge commit"]
  expected_head_sha : string option; [@key "expectedHeadSha"] [@option] [@description "The expected SHA of the pull request's HEAD ref"]
}
[@@deriving of_json, jsonschema]

type pull_create = {
  owner : string; [@description "Repository owner"]
  repo : string; [@description "Repository name"]
  title : string; [@description "PR title"]
  head : string; [@description "Branch containing changes"]
  base : string; [@description "Branch to merge into"]
  body : string option; [@option] [@description "PR description"]
  draft : Derived.Flag.t option; [@option] [@description "Create as draft PR"]
  maintainer_can_modify : Derived.Flag.t option; [@option] [@description "Allow maintainer edits"]
  reviewers : string list option; [@option] [@description "GitHub usernames to request reviews from"]
}
[@@deriving of_json, jsonschema]

type pull_update = {
  owner : string; [@description "Repository owner"]
  repo : string; [@description "Repository name"]
  pull_number : Derived.Number.t; [@key "pullNumber"] [@description "Pull request number to update"]
  title : string option; [@option] [@description "New title"]
  body : string option; [@option] [@description "New description"]
  state : set_state option; [@option] [@description "New state"]
  draft : Derived.Flag.t option; [@option] [@description "Mark pull request as draft (true) or ready for review (false)"]
  base : string option; [@option] [@description "New base branch name"]
  reviewers : string list option; [@option] [@description "GitHub usernames to request reviews from"]
}
[@@deriving of_json, jsonschema]

type pulls_searched = {
  query : string; [@description "Search query using GitHub pull request search syntax"]
  owner : string option; [@option] [@description "Optional repository owner"]
  repo : string option; [@option] [@description "Optional repository name"]
  sort : string option; [@option] [@description "Sort field"]
  order : string option; [@option] [@description "Sort order"]
  page : Derived.Number.t option; [@option] [@description "Page number"]
  per_page : Derived.Number.t option; [@key "perPage"] [@option] [@description "Results per page"]
}
[@@deriving of_json, jsonschema]

type code_searched = {
  query : string; [@description "Search query: terms plus qualifiers such as repo:owner/repo, path:dir, language:typescript"]
  sort : string option; [@option] [@description "Sort field ('indexed' only)"]
  order : string option; [@option] [@description "Sort order"]
  page : Derived.Number.t option; [@option] [@description "Page number"]
  per_page : Derived.Number.t option; [@key "perPage"] [@option] [@description "Results per page"]
}
[@@deriving of_json, jsonschema]

(** What actions_list lists. *)
type actions_listing =
  | List_workflows [@name "list_workflows"]
  | List_workflow_runs [@name "list_workflow_runs"]
  | List_workflow_jobs [@name "list_workflow_jobs"]
  | List_workflow_run_artifacts [@name "list_workflow_run_artifacts"]
[@@deriving of_json, jsonschema] [@@compact_variants]

(** The runs list_workflow_runs keeps by where they stand. *)
type run_filter =
  | Queued_runs [@name "queued"]
  | Running_runs [@name "in_progress"]
  | Completed_runs [@name "completed"]
  | Succeeded_runs [@name "success"]
  | Failed_runs [@name "failure"]
  | Cancelled_runs [@name "cancelled"]
[@@deriving of_json, jsonschema] [@@compact_variants]

type runs_filter = {
  actor : string option; [@option] [@description "Who started the run"]
  branch : string option; [@option] [@description "The branch it ran on"]
  event : string option; [@option] [@description "What started it"]
  status : run_filter option; [@option] [@description "Where it stands"]
}
[@@deriving of_json, jsonschema]

(** Which jobs of a run to list. *)
type jobs_kept = Latest [@name "latest"] | All_jobs [@name "all"] [@@deriving of_json, jsonschema] [@@compact_variants]

type jobs_filter = { filter : jobs_kept option [@option] [@description "latest or all"] } [@@deriving of_json, jsonschema]

type actions_list = {
  owner : string; [@description "Repository owner"]
  repo : string; [@description "Repository name"]
  method_ : actions_listing; [@key "method"] [@description "The action to perform"]
  resource_id : Resource.t option;
      [@option] [@description "A workflow id or file name for list_workflow_runs, a run id for list_workflow_jobs and list_workflow_run_artifacts"]
  workflow_runs_filter : runs_filter option; [@option] [@description "Filters for workflow runs: actor, branch, event, status"]
  workflow_jobs_filter : jobs_filter option; [@option] [@description "Filters for workflow jobs: filter (latest or all)"]
  page : Derived.Number.t option; [@option] [@description "Page number"]
  per_page : Derived.Number.t option; [@key "perPage"] [@option] [@description "Results per page"]
}
[@@deriving of_json, jsonschema]

(** What actions_get gets. *)
type actions_getting =
  | Get_workflow [@name "get_workflow"]
  | Get_workflow_run [@name "get_workflow_run"]
  | Get_workflow_job [@name "get_workflow_job"]
  | Download_workflow_run_artifact [@name "download_workflow_run_artifact"]
  | Get_workflow_run_usage [@name "get_workflow_run_usage"]
  | Get_workflow_run_logs_url [@name "get_workflow_run_logs_url"]
[@@deriving of_json, jsonschema] [@@compact_variants]

type actions_get = {
  owner : string; [@description "Repository owner"]
  repo : string; [@description "Repository name"]
  method_ : actions_getting; [@key "method"] [@description "The method to execute"]
  resource_id : Resource.t; [@description "The unique identifier of the resource"]
}
[@@deriving of_json, jsonschema]

(** What actions_run_trigger does. *)
type actions_triggering =
  | Run_workflow [@name "run_workflow"]
  | Rerun_workflow_run [@name "rerun_workflow_run"]
  | Rerun_failed_jobs [@name "rerun_failed_jobs"]
  | Cancel_workflow_run [@name "cancel_workflow_run"]
  | Delete_workflow_run_logs [@name "delete_workflow_run_logs"]
[@@deriving of_json, jsonschema] [@@compact_variants]

type actions_trigger = {
  owner : string; [@description "Repository owner"]
  repo : string; [@description "Repository name"]
  method_ : actions_triggering; [@key "method"] [@description "The method to execute"]
  run_id : Derived.Number.t option; [@option] [@description "The ID of the workflow run"]
  workflow_id : string option; [@option] [@description "The workflow ID or file name, for run_workflow"]
  ref_ : string option; [@key "ref"] [@option] [@description "The git reference, for run_workflow"]
  inputs : Derived.Foreign.t option; [@option] [@description "Inputs the workflow accepts, for run_workflow"]
}
[@@deriving of_json, jsonschema]

type job_logs = {
  owner : string; [@description "Repository owner"]
  repo : string; [@description "Repository name"]
  job_id : Derived.Number.t option; [@option] [@description "The unique identifier of the workflow job"]
  run_id : Derived.Number.t option; [@option] [@description "Workflow run id (required when using failed_only)"]
  failed_only : Derived.Flag.t option; [@option] [@description "When true, gets logs for all failed jobs in run_id"]
  return_content : Derived.Flag.t option; [@option] [@description "Returns actual log content instead of URLs"]
  tail_lines : Derived.Number.t option; [@option] [@description "Number of lines to return from the end of the log"]
}
[@@deriving of_json, jsonschema]

(** Which notifications to list. *)
type notifications_kept =
  | Default [@name "default"]
  | Include_read_notifications [@name "include_read_notifications"]
  | Only_participating [@name "only_participating"]
[@@deriving of_json, jsonschema] [@@compact_variants]

type notifications_wanted = {
  filter : notifications_kept option; [@option] [@description "Filter notifications"]
  since : string option; [@option] [@description "Only show notifications updated after the given time"]
  before : string option; [@option] [@description "Only show notifications updated before the given time"]
  owner : string option; [@option] [@description "Optional repository owner"]
  repo : string option; [@option] [@description "Optional repository name"]
  page : Derived.Number.t option; [@option] [@description "Page number"]
  per_page : Derived.Number.t option; [@key "perPage"] [@option] [@description "Results per page"]
}
[@@deriving of_json, jsonschema]

type notification_wanted = { notification_id : string [@key "notificationID"] [@description "The ID of the notification"] } [@@deriving of_json, jsonschema]

(** What a dismissed notification becomes. *)
type dismissal = Read [@name "read"] | Gone [@name "done"] [@@deriving json, jsonschema] [@@compact_variants]

type dismissed = {
  thread_id : string; [@key "threadID"] [@description "The ID of the notification thread"]
  state : dismissal; [@description "The new state of the notification"]
}
[@@deriving of_json, jsonschema]

type all_read = {
  last_read_at : string option; [@key "lastReadAt"] [@option] [@description "Describes the last point that notifications were checked"]
  owner : string option; [@option] [@description "Optional repository owner"]
  repo : string option; [@option] [@description "Optional repository name"]
}
[@@deriving of_json, jsonschema]

type categories_wanted = { owner : string; [@description "Repository owner"] repo : string option [@option] [@description "Repository name"] }
[@@deriving of_json, jsonschema]

type discussions_wanted = {
  owner : string; [@description "Repository owner"]
  repo : string option; [@option] [@description "Repository name"]
  category : string option; [@option] [@description "Filter by discussion category ID"]
  order_by : string option; [@key "orderBy"] [@option] [@description "Order discussions by field"]
  direction : string option; [@option] [@description "Order direction"]
  per_page : Derived.Number.t option; [@key "perPage"] [@option] [@description "Results per page"]
  after : string option; [@option] [@description "Cursor"]
}
[@@deriving of_json, jsonschema]

type discussion_wanted = {
  owner : string; [@description "Repository owner"]
  repo : string; [@description "Repository name"]
  discussion_number : Derived.Number.t; [@key "discussionNumber"] [@description "Discussion number"]
}
[@@deriving of_json, jsonschema]

type discussion_comments_wanted = {
  owner : string; [@description "Repository owner"]
  repo : string; [@description "Repository name"]
  discussion_number : Derived.Number.t; [@key "discussionNumber"] [@description "Discussion number"]
  include_replies : Derived.Flag.t option; [@key "includeReplies"] [@option] [@description "Include each top-level comment's replies"]
  per_page : Derived.Number.t option; [@key "perPage"] [@option] [@description "Results per page"]
  after : string option; [@option] [@description "Cursor"]
}
[@@deriving of_json, jsonschema]

(** What discussion_comment_write does. *)
type discussion_writing =
  | Add [@name "add"]
  | Reply [@name "reply"]
  | Update_comment [@name "update"]
  | Delete_comment [@name "delete"]
  | Mark_answer [@name "mark_answer"]
  | Unmark_answer [@name "unmark_answer"]
[@@deriving json, jsonschema] [@@compact_variants]

type discussion_write = {
  method_ : discussion_writing; [@key "method"] [@description "Write operation to perform on a discussion comment"]
  owner : string option; [@option] [@description "Repository owner"]
  repo : string option; [@option] [@description "Repository name"]
  discussion_number : Derived.Number.t option; [@key "discussionNumber"] [@option] [@description "Discussion number"]
  body : string option; [@option] [@description "Comment content"]
  comment_node_id : string option; [@key "commentNodeID"] [@option] [@description "The Node ID of the discussion comment"]
}
[@@deriving of_json, jsonschema]

type projects_list = {
  method_ : Wire.project_reading; [@key "method"] [@description "The action to perform"]
  owner : string; [@description "The owner (user or organization login)"]
  owner_type : string option; [@option] [@description "user or org"]
  project_number : Derived.Number.t option; [@option] [@description "The project's number"]
  query : string option; [@option] [@description "Filter/query string"]
  fields : string list option; [@option] [@description "Field IDs to include"]
  field_names : string list option; [@option] [@description "Field names to include"]
  per_page : Derived.Number.t option; [@key "perPage"] [@option] [@description "Results per page"]
  after : string option; [@option] [@description "Forward pagination cursor"]
}
[@@deriving of_json, jsonschema]

(** What projects_write does. *)
type projects_writing =
  | Update_project_item [@name "update_project_item"]
  | Add_project_item [@name "add_project_item"]
  | Delete_project_item [@name "delete_project_item"]
[@@deriving of_json, jsonschema] [@@compact_variants]

type updated_field = { name : string option; [@option] [@description "The field's name, such as Status"] value : Chosen.t option [@option] [@description "The option to set"] }
[@@deriving of_json, jsonschema]

(** What a project item is. *)
type item_type = Issue_item [@name "issue"] | Pull_item [@name "pull_request"] [@@deriving of_json, jsonschema] [@@compact_variants]

type projects_write = {
  method_ : projects_writing; [@key "method"] [@description "The method to execute"]
  owner : string; [@description "The project owner"]
  owner_type : string option; [@option] [@description "user or org"]
  project_number : Derived.Number.t option; [@option] [@description "The project's number"]
  item_id : Derived.Number.t option; [@option] [@description "The project item ID"]
  updated_field : updated_field option; [@option] [@description "The field/value to apply, {\"name\": \"Status\", \"value\": ...}"]
  item_type : item_type option; [@option] [@description "issue or pull_request"]
  issue_number : Derived.Number.t option; [@option] [@description "The issue number"]
  pull_request_number : Derived.Number.t option; [@option] [@description "The pull request number"]
  item_owner : string option; [@option] [@description "The owner of the item's repository"]
  item_repo : string option; [@option] [@description "The item's repository"]
}
[@@deriving of_json, jsonschema]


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
  let required key = Option.to_result ~none:(failure "missing_argument" (Tool.Named key) ("Missing argument " ^ key)) in
  let repository owner repo =
    if String.lowercase_ascii owner = String.lowercase_ascii owner_name && String.lowercase_ascii repo = String.lowercase_ascii repo_name then Ok ()
    else Error (missing "repository" (Tool.Named (owner ^ "/" ^ repo)))
  in
  let ( let* ) = Result.bind in
  let page ?at ?size items =
    let size = Derived.Number.value ~default:30 size and at = Derived.Number.value ~default:1 at in
    List.filteri (fun index _ -> index >= (at - 1) * size && index < at * size) items
  in
  let user ?details login : Wire.user =
    {
      login;
      type_ = (if String.ends_with ~suffix:"[bot]" login || login = "Copilot" then Bot else Person);
      id = Hashtbl.hash login mod 9_000_000;
      profile_url = "https://github.com/" ^ login;
      avatar_url = "https://avatars.githubusercontent.com/" ^ login;
      details;
    }
  in
  let repo_ref : Wire.repo_ref = { id = 41_000_017; name = repo_name; full_name; private_ = false; html_url = site } in
  let association login : Wire.association =
    if List.mem_assoc login world.collaborators then if login = owner_name then Owner else Member else Outsider
  in
  let comment_json kind number (c : comment) : Wire.issue_comment =
    {
      id = c.id;
      body = c.body;
      html_url = Printf.sprintf "%s/%s/%d#issuecomment-%d" site kind number c.id;
      user = user c.author;
      author_association = association c.author;
      created_at = c.at;
      updated_at = c.at;
    }
  in
  let job_progress (job : job) =
    if List.exists (fun (s : step) -> s.progress = In_progress) job.steps then In_progress
    else if List.for_all (fun (s : step) -> s.progress = Queued) job.steps then Queued
    else if List.exists (fun (s : step) -> s.progress = Completed Failure) job.steps then Completed Failure
    else if List.exists (fun (s : step) -> s.progress = Completed Cancelled) job.steps then Completed Cancelled
    else if List.exists (fun (s : step) -> s.progress = Queued) job.steps then In_progress
    else Completed Success
  in
  let conclusion_of : conclusion -> Wire.conclusion = function Success -> Succeeded | Failure -> Failed | Cancelled -> Stopped | Skipped -> Passed_over in
  let status_of : progress -> Wire.status * Wire.conclusion option = function
    | Queued -> (Waiting, None)
    | In_progress -> (Running, None)
    | Completed conclusion -> (Done, Some (conclusion_of conclusion))
  in
  let latest_run (p : pull) = List.find_opt (fun (r : run) -> r.pull = Some p.number || (r.branch = p.head && r.pull = None)) !runs in
  let checks (p : pull) = Option.fold ~none:`None ~some:(fun (r : run) -> match r.progress with Completed Success -> `Passed | Completed _ -> `Failed | _ -> `Pending) (latest_run p) in
  let verdicts (p : pull) =
    List.fold_left (fun acc (r : review) -> (r.reviewer, r.verdict) :: List.remove_assoc r.reviewer acc) [] p.reviews
  in
  let approvals p = List.length (List.filter (fun (_, v) -> v = Approved) (verdicts p)) in
  let blocked_by_changes p = List.exists (fun (_, v) -> v = Changes_requested) (verdicts p) in
  let mergeable (p : pull) : Wire.mergeable =
    match p.state with
    | Draft -> Unready
    | Merged _ | Shut _ -> Unknown
    | Ready -> if checks p = `Passed && approvals p >= 2 && not (blocked_by_changes p) then Clean else Blocked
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
  let pull_state (p : pull) : Wire.state = match p.state with Draft | Ready -> Opened | Merged _ | Shut _ -> Closed in
  let graph_state (p : pull) : Wire.graph_state = match p.state with Merged _ -> Graph_merged | Shut _ -> Graph_closed | Draft | Ready -> Graph_open in
  let issue_info (i : issue) : Wire.issue =
    let state, state_reason, closed_at, closed_by =
      match i.state with
      | Open -> (Wire.Opened, None, None, None)
      | Closed { by; at; reason } -> (Wire.Closed, Some (match reason with Completed -> Wire.Finished | Not_planned -> Wire.Not_planned), Some at, Some by)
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
      user = user i.author;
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
      draft = p.state = Draft;
      merged;
      mergeable_state = mergeable p;
      html_url = Printf.sprintf "%s/pull/%d" site p.number;
      user = user p.author;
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
  let pull_as_issue p : Wire.issue =
    let p = pull_info p in
    {
      number = p.number; title = p.title; body = p.body; state = p.state; state_reason = None;
      closed_at = p.closed_at; closed_by = None; draft = Some p.draft; html_url = p.html_url; user = p.user; author_association = None;
      labels = p.labels; assignees = p.assignees; milestone = p.milestone; comments = p.comments; created_at = p.created_at; updated_at = p.updated_at;
      has_parent = None; has_children = None; closed_by_pull_requests = None;
    }
  in
  let find_issue n = List.find_opt (fun (i : issue) -> i.number = n) !issues in
  let find_pull n = List.find_opt (fun (p : pull) -> p.number = n) !pulls in
  let pull_of n = Option.to_result ~none:(missing "pull request" (Tool.Numbered n)) (find_pull n) in
  let replace_issue (i : issue) = issues := List.map (fun (x : issue) -> if x.number = i.number then i else x) !issues in
  let replace_pull (p : pull) = pulls := List.map (fun (x : pull) -> if x.number = p.number then p else x) !pulls in
  let git arguments =
    match Git.run root arguments with Ok text -> Some text | Error _ -> None
  in
  let bare given =
    List.fold_left (fun text prefix -> if String.starts_with ~prefix text then String.sub text (String.length prefix) (String.length text - String.length prefix) else text) given [ "refs/heads/"; "refs/tags/" ]
  in
  let resolved reference =
    let candidates = Option.fold ~none:[ "HEAD" ] ~some:(fun given -> [ bare given; "HEAD" ]) reference in
    Option.value ~default:"HEAD" (List.find_opt (fun candidate -> Option.is_some (git [ "rev-parse"; "--verify"; "--quiet"; candidate ^ "^{commit}" ])) candidates)
  in
  let entry (kind : Wire.entry_kind) path sha size : Wire.tree_entry =
    {
      type_ = kind;
      name = Filename.basename path;
      path;
      sha;
      size;
      html_url = Printf.sprintf "%s/%s/%s/%s" site (match kind with Directory -> "tree" | Document -> "blob") world.default_branch path;
    }
  in
  let tree_entries reference path depth =
    Option.map
      (fun output ->
        List.filter_map
          (fun line ->
            match String.index_opt line '\t' with
            | None -> None
            | Some tab -> (
                let meta = String.split_on_char ' ' (String.sub line 0 tab) |> List.filter (fun part -> part <> "") in
                let file = String.sub line (tab + 1) (String.length line - tab - 1) in
                let kind_of : string -> Wire.object_kind option = function "blob" -> Some Blob | "tree" -> Some Tree | "commit" -> Some Submodule | _ -> None in
                match meta with
                | [ mode; kind; sha; size ] -> Option.map (fun kind -> (mode, kind, sha, int_of_string_opt (String.trim size), file)) (kind_of kind)
                | _ -> None))
          (String.split_on_char '\n' output))
      (git
         ([ "ls-tree"; "-l" ]
         @ (match depth with `Recursive -> [ "-r"; "-t" ] | `Flat -> [])
         @ [ resolved reference ]
         @ match path with "" -> [] | dir -> [ "--"; (if String.ends_with ~suffix:"/" dir then dir else dir ^ "/") ]))
  in
  let commit_json ?files (c : commit) : Wire.commit =
    let who : Wire.commit_identity = { name = c.author; email = c.author ^ "@users.noreply.github.com"; date = c.date } in
    let known = if List.mem_assoc c.author world.collaborators then Some (user c.author) else None in
    { sha = c.sha; html_url = site ^ "/commit/" ^ c.sha; commit = { message = c.message; author = who; committer = who }; author = known; committer = known; files }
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
    List.rev (snd (List.fold_left (fun (at, acc) (s : step) -> (at + s.seconds, (s, at, at + s.seconds) :: acc)) (start, []) job.steps))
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
      workflow_name = Option.map (fun (w : workflow) -> w.name) (Option.bind r workflow_of);
      status;
      conclusion;
      head_branch = Option.map (fun (r : run) -> r.branch) r;
      head_sha = Option.map (fun (r : run) -> r.sha) r;
      html_url = Printf.sprintf "%s/actions/runs/%d/job/%d" site job.run job.id;
      run_attempt = Option.value ~default:1 (Hashtbl.find_opt attempts job.run);
      runner_name = "GitHub Actions 12";
      labels = [ "ubuntu-latest" ];
      steps =
        List.mapi
          (fun index ((s : step), at, finish) : Wire.job_step ->
            let status, conclusion = status_of s.progress in
            let started_at, completed_at =
              match s.progress with
              | Queued -> (None, None)
              | In_progress -> (Some (iso_of at), None)
              | Completed _ -> (Some (iso_of at), Some (iso_of finish))
            in
            { name = s.name; status; conclusion; number = index + 1; started_at; completed_at })
          timed;
      created_at = Option.map (fun (r : run) -> r.started) r;
      started_at = iso_of first;
      completed_at = (match job_progress job with Completed _ -> Some (iso_of last) | Queued | In_progress -> None);
    }
  in
  let run_json (r : run) : Wire.run =
    let status, conclusion = status_of r.progress in
    let w = workflow_of r in
    let duration = List.fold_left (fun total (job : job) -> if job.run = r.id then max total (List.fold_left (fun t (s : step) -> t + s.seconds) 0 job.steps) else total) 0 !jobs in
    {
      id = r.id;
      name = Option.map (fun (w : workflow) -> w.name) w;
      display_title = r.title;
      workflow_id = r.workflow;
      run_number = r.number;
      run_attempt = Option.value ~default:1 (Hashtbl.find_opt attempts r.id);
      event = r.event;
      status;
      conclusion;
      head_branch = r.branch;
      head_sha = r.sha;
      head_commit = { message = r.title };
      path = Option.map (fun (w : workflow) -> w.path) w;
      html_url = Printf.sprintf "%s/actions/runs/%d" site r.id;
      pull_requests = Option.to_list r.pull;
      actor = user r.actor;
      triggering_actor = user r.actor;
      created_at = r.started;
      updated_at = iso_of (epoch_of r.started + duration + 8);
      run_started_at = r.started;
    }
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
        | Some ("is", "open") | Some ("state", "open") -> pull_state p = Opened
        | Some ("is", "closed") | Some ("state", "closed") -> pull_state p = Closed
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
  let search_result items : _ Wire.search_results = { total_count = List.length items; incomplete_results = false; items } in
  let no_pages : Wire.page_endpoints = { has_next_page = false; has_previous_page = false; start_cursor = ""; end_cursor = "" } in
  let thread_id (t : thread) = Option.fold ~none:"PRRT_kwDO0" ~some:(fun (c : comment) -> "PRRT_kwDO" ^ string_of_int c.id) (List.nth_opt t.replies 0) in
  let thread_json (p : pull) (t : thread) : Wire.review_thread =
    {
      id = thread_id t;
      is_resolved = t.resolution = Resolved;
      is_outdated = false;
      is_collapsed = t.resolution = Resolved;
      comments =
        List.map
          (fun (c : comment) : Wire.thread_comment ->
            {
              body = c.body;
              path = t.path;
              line = t.line;
              original_line = t.line;
              side = (match t.side with Left -> Before | Right -> After);
              author = c.author;
              created_at = c.at;
              updated_at = c.at;
              html_url = Printf.sprintf "%s/pull/%d#discussion_r%d" site p.number c.id;
            })
          t.replies;
      total_count = List.length t.replies;
    }
  in
  let review_state : verdict -> Wire.review_state = function Approved -> Approval | Changes_requested -> Change_request | Commented -> Comment_only in
  let review_json (p : pull) index (r : review) : Wire.pull_review =
    {
      id = (p.number * 1000) + index + 1;
      state = review_state r.verdict;
      body = r.body;
      html_url = Printf.sprintf "%s/pull/%d#pullrequestreview-%d" site p.number ((p.number * 1000) + index + 1);
      user = user r.reviewer;
      commit_id = Option.fold ~none:"" ~some:(fun (c : commit) -> c.sha) (List.nth_opt (List.rev p.commits) 0);
      submitted_at = r.at;
      author_association = association r.reviewer;
    }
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
  let check_runs (p : pull) : Wire.check_run list =
    Option.fold ~none:[]
      ~some:(fun (r : run) ->
        List.filter_map
          (fun (job : job) ->
            if job.run <> r.id then None
            else
              let info = job_info job in
              Some
                ({
                   id = info.id; name = info.name; status = info.status; conclusion = info.conclusion; html_url = info.html_url;
                   started_at = info.started_at; completed_at = info.completed_at;
                   details_url = Some (Printf.sprintf "%s/actions/runs/%d/job/%d" site r.id job.id);
                   app = { slug = "github-actions"; name = "GitHub Actions" };
                 }
                  : Wire.check_run))
          !jobs)
      (latest_run p)
    @ List.filter_map
        (fun (check : check) ->
          if check.pull <> p.number then None
          else
            Some
              ({
                 id = Hashtbl.hash (check.pull, check.name) mod 9_000_000;
                 name = check.name;
                 status = Done;
                 conclusion = Some (conclusion_of check.conclusion);
                 html_url = Printf.sprintf "%s/pull/%d/checks" site p.number;
                 started_at = p.created;
                 completed_at = Some p.created;
                 details_url = None;
                 app = { slug = check.app; name = check.app };
               }
                : Wire.check_run))
        world.checks
  in
  let respond ?state ?user ?thread_id message = Wire.response_to_json { message; state; user; thread_id } in
  let rerun jobs_rerun (r : run) =
    Hashtbl.replace attempts r.id (1 + Option.value ~default:1 (Hashtbl.find_opt attempts r.id));
    runs := List.map (fun (x : run) -> if x.id = r.id then { x with progress = Queued; started = now () } else x) !runs;
    let rerun_job (job : job) = match (jobs_rerun, job_progress job) with `Every_job, _ | `Failed_jobs, Completed (Failure | Cancelled) -> true | `Failed_jobs, _ -> false in
    jobs :=
      List.map
        (fun (job : job) ->
          if job.run = r.id && rerun_job job then { job with steps = List.map (fun (s : step) -> { s with progress = Queued; seconds = 0; output = [] }) job.steps } else job)
        !jobs
  in
  let notification_json (n : notification) : Wire.notification =
    let (kind : Wire.subject_kind), url =
      match n.subject with
      | Issue number -> (Issue_subject, Printf.sprintf "%s/issues/%d" api number)
      | Pull number -> (Pull_subject, Printf.sprintf "%s/pulls/%d" api number)
      | Run id -> (Suite_subject, Printf.sprintf "%s/actions/runs/%d" api id)
      | Tagged tag -> (Release_subject, Printf.sprintf "%s/releases/tags/%s" api tag)
      | Discussion number -> (Discussion_subject, Printf.sprintf "%s/discussions/%d" api number)
    in
    {
      id = n.thread;
      repository = repo_ref;
      subject = { title = n.title; type_ = kind; url };
      reason = n.reason;
      unread = n.unread = `Unread;
      updated_at = n.updated;
      last_read_at = (match n.unread with `Read -> Some n.updated | `Unread -> None);
    }
  in
  let release_json (r : release) : Wire.release =
    {
      id = r.id;
      tag_name = r.tag;
      name = r.name;
      body = r.body;
      html_url = site ^ "/releases/tag/" ^ r.tag;
      prerelease = (match r.publication with Prerelease _ -> true | _ -> false);
      draft = r.publication = Unpublished;
      author = user r.author;
      published_at = (match r.publication with Unpublished -> None | Prerelease at | Published at -> Some at);
    }
  in
  let subject_content : subject -> (Wire.subject_kind * Wire.subject) option = function
    | Issue n ->
        Option.map
          (fun (i : issue) ->
            ( Wire.Issue_subject,
              {
                Wire.number = i.number; title = i.title; state = (if i.state = Open then Graph_open else Graph_closed);
                html_url = Printf.sprintf "%s/issues/%d" site i.number; repository = full_name; author = i.author;
                assignees = i.assignees; labels = i.labels; draft = None;
              } ))
          (find_issue n)
    | Pull n ->
        Option.map
          (fun (p : pull) ->
            ( Wire.Pull_subject,
              {
                Wire.number = p.number; title = p.title; state = graph_state p;
                html_url = Printf.sprintf "%s/pull/%d" site p.number; repository = full_name; author = p.author;
                assignees = p.assignees; labels = p.labels; draft = Some (p.state = Draft);
              } ))
          (find_pull n)
    | Run _ | Tagged _ | Discussion _ -> None
  in
  let option_json name : Wire.field_option = { id = String.sub (Digest.to_hex (Digest.string name)) 0 8; name; color = "GRAY" } in
  let card_json (c : card) : Wire.project_card option =
    Option.map
      (fun (kind, (content : Wire.subject)) : Wire.project_card ->
        {
          id = c.item;
          node_id = "PVTI_lADO" ^ string_of_int c.item;
          content_type = kind;
          content;
          fields =
            ( { id = 101; name = "Title"; data_type = Title_field; value = content.title },
              { id = 102; name = "Status"; data_type = Single_select; value = option_json c.status },
              { id = 103; name = "Priority"; data_type = Single_select; value = option_json c.priority } );
        })
      (subject_content c.content)
  in
  let new_comment author body = { id = next () * 100; author; at = now (); body } in
  [
    Tool.typed ~name:"get_me" ~about:"Get details of the authenticated GitHub user." Tool.Reads Derived.nothing Wire.user_to_json (fun () ->
        Ok (user ~details:{ name = String.capitalize_ascii world.me; company = owner_name } world.me));
    Tool.typed ~name:"search_repositories" ~about:"Find GitHub repositories by name, description, readme, topics or other metadata." Tool.Reads
      { Derived.schema = searched_repositories_jsonschema; of_json = searched_repositories_of_json }
      (Wire.search_results_to_json Wire.repository_to_json)
      (fun ({ query; _ } : searched_repositories) ->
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
        let found : Wire.repository =
          {
            id = 41_000_017;
            name = repo_name;
            full_name;
            description = world.description;
            html_url = site;
            homepage = world.homepage;
            language = "TypeScript";
            stargazers_count = world.stars;
            forks_count = world.forks;
            subscribers_count = world.watchers;
            watchers_count = world.stars;
            open_issues_count = List.length (List.filter (fun (i : issue) -> i.state = Open) !issues) + List.length (List.filter (fun p -> pull_state p = Opened) !pulls);
            updated_at = Option.fold ~none:"" ~some:(fun (c : commit) -> c.date) (List.nth_opt !commits 0);
            created_at = "2023-01-18T10:00:00Z";
            topics = world.topics;
            private_ = false;
            fork = true;
            archived = false;
            default_branch = world.default_branch;
          }
        in
        Ok (search_result (if matches then [ found ] else [])));
    Tool.typed ~name:"get_file_contents" ~about:"Get the contents of a file or directory from a GitHub repository." Tool.Reads
      { Derived.schema = file_wanted_jsonschema; of_json = file_wanted_of_json } Fun.id
      (fun ({ owner; repo; path; ref_; sha } : file_wanted) ->
        let* () = repository owner repo in
        let path = Option.value ~default:"" path |> fun p -> if String.starts_with ~prefix:"/" p then String.sub p 1 (String.length p - 1) else p in
        let reference = Option.fold ~none:ref_ ~some:Option.some sha in
        let commit = resolved reference in
        match (path, git [ "cat-file"; "-t"; commit ^ ":" ^ path ]) with
        | _, Some kind when String.trim kind = "blob" ->
            let content = Option.value ~default:"" (git [ "show"; commit ^ ":" ^ path ]) in
            let blob = String.trim (Option.value ~default:"" (git [ "rev-parse"; commit ^ ":" ^ path ])) in
            Ok
              (Wire.file_content_to_json
                 {
                   text = Printf.sprintf "successfully downloaded text file (SHA: %s)" blob;
                   resources =
                     [
                       {
                         uri = Printf.sprintf "repo://%s/%s/refs/heads/%s/contents/%s" owner_name repo_name (Option.fold ~none:world.default_branch ~some:bare reference) path;
                         mime_type = "text/plain; charset=utf-8";
                         text = content;
                       };
                     ];
                 })
        | _, (Some _ | None) when path = "" || Option.is_some (git [ "cat-file"; "-t"; commit ^ ":" ^ path ]) ->
            Ok
              (list_to_json Wire.tree_entry_to_json
                 (List.map
                    (fun (_, (kind : Wire.object_kind), sha, size, file) ->
                      entry (match kind with Tree -> Directory | Blob | Submodule -> Document) file sha (Option.value ~default:0 size))
                    (Option.value ~default:[] (tree_entries reference path `Flat))))
        | _ -> Error (missing "file" (Tool.Named path)));
    Tool.typed ~name:"get_repository_tree" ~about:"Get the tree structure (files and directories) of a GitHub repository at a specific ref or SHA." Tool.Reads
      { Derived.schema = tree_wanted_jsonschema; of_json = tree_wanted_of_json } Wire.tree_to_json
      (fun ({ owner; repo; tree_sha; recursive; path_filter } : tree_wanted) ->
        let* () = repository owner repo in
        let depth = Derived.Flag.fold ~on:`Recursive ~off:`Flat recursive in
        let filter = Option.value ~default:"" path_filter in
        let entries = List.filter (fun (_, _, _, _, file) -> String.starts_with ~prefix:filter file) (Option.value ~default:[] (tree_entries tree_sha "" depth)) in
        let tree = String.trim (Option.value ~default:"" (git [ "rev-parse"; resolved tree_sha ^ "^{tree}" ])) in
        Ok
          {
            Wire.sha = tree;
            truncated = false;
            tree =
              List.map
                (fun (mode, kind, sha, size, file) : Wire.repository_tree_entry ->
                  { path = file; kind; mode; sha; url = api ^ "/git/" ^ string_of_json (Wire.object_kind_to_json kind) ^ "s/" ^ sha; size })
                entries;
            tree_sha = tree;
            owner = owner_name;
            repo = repo_name;
            recursive = depth = `Recursive;
            count = List.length entries;
          });
    Tool.typed ~name:"list_branches" ~about:"List branches in a GitHub repository." Tool.Reads { Derived.schema = paged_jsonschema; of_json = paged_of_json }
      (list_to_json Wire.branch_to_json)
      (fun ({ owner; repo; page = at; per_page = size } : paged) ->
        let* () = repository owner repo in
        Ok (page ?at ?size (List.map (fun (name, sha, protection) : Wire.branch -> { name; sha; protected = protection = `Protected }) !branches)));
    Tool.typed ~name:"list_tags" ~about:"List git tags in a GitHub repository." Tool.Reads { Derived.schema = paged_jsonschema; of_json = paged_of_json }
      (list_to_json Wire.tag_to_json)
      (fun ({ owner; repo; _ } : paged) ->
        let* () = repository owner repo in
        Ok (List.map (fun (name, sha) : Wire.tag -> { name; sha }) world.tags));
    Tool.typed ~name:"list_commits" ~about:"Get list of commits of a branch in a GitHub repository." Tool.Reads
      { Derived.schema = commits_wanted_jsonschema; of_json = commits_wanted_of_json } (list_to_json Wire.commit_to_json)
      (fun ({ owner; repo; sha; path; author; page = at; per_page = size } : commits_wanted) ->
        let* () = repository owner repo in
        let branch = Option.value ~default:world.default_branch sha in
        let story = Option.fold ~none:!commits ~some:(fun (p : pull) -> List.rev p.commits @ !commits) (List.find_opt (fun (p : pull) -> p.head = branch) !pulls) in
        let story = List.filter (fun (c : commit) -> Option.fold ~none:true ~some:(fun p -> List.mem p c.files) path) story in
        let story = List.filter (fun (c : commit) -> Option.fold ~none:true ~some:(fun a -> c.author = a) author) story in
        let older = Option.fold ~none:(local_commits path 30) ~some:(fun _ -> []) author in
        Ok (page ?at ?size (List.map commit_json (story @ older))));
    Tool.typed ~name:"get_commit" ~about:"Get details for a commit from a GitHub repository." Tool.Reads
      { Derived.schema = commit_wanted_jsonschema; of_json = commit_wanted_of_json } Wire.commit_to_json
      (fun ({ owner; repo; sha = wanted; _ } : commit_wanted) ->
        let* () = repository owner repo in
        let all = !commits @ List.concat_map (fun (p : pull) -> p.commits) !pulls in
        match List.find_opt (fun (c : commit) -> c.sha = wanted || String.starts_with ~prefix:wanted c.sha) all with
        | Some c -> Ok (commit_json ~files:(List.map (fun filename : Wire.commit_file -> { filename; status = Modified_file }) c.files) c)
        | None ->
            Option.to_result ~none:(missing "commit" (Tool.Named wanted))
              (Option.map (fun c -> commit_json ~files:[] c) (List.find_opt (fun (c : commit) -> String.starts_with ~prefix:wanted c.sha) (local_commits None 200))));
    Tool.typed ~name:"list_releases" ~about:"List releases in a GitHub repository." Tool.Reads { Derived.schema = paged_jsonschema; of_json = paged_of_json }
      (list_to_json Wire.release_to_json)
      (fun ({ owner; repo; _ } : paged) ->
        let* () = repository owner repo in
        Ok (List.map release_json !releases));
    Tool.typed ~name:"get_latest_release" ~about:"Get the latest release in a GitHub repository." Tool.Reads
      { Derived.schema = in_repository_jsonschema; of_json = in_repository_of_json } Wire.release_to_json
      (fun ({ owner; repo } : in_repository) ->
        let* () = repository owner repo in
        Option.to_result ~none:(missing "release" (Tool.Named "latest"))
          (Option.map release_json (List.find_opt (fun (r : release) -> match r.publication with Published _ -> true | _ -> false) !releases)));
    Tool.typed ~name:"get_release_by_tag" ~about:"Get a specific release by its tag name in a GitHub repository." Tool.Reads
      { Derived.schema = tagged_jsonschema; of_json = tagged_of_json } Wire.release_to_json
      (fun ({ owner; repo; tag } : tagged) ->
        let* () = repository owner repo in
        Option.to_result ~none:(missing "release" (Tool.Named tag)) (Option.map release_json (List.find_opt (fun (r : release) -> r.tag = tag) !releases)));
    Tool.typed ~name:"list_issues"
      ~about:"List issues in a GitHub repository. For pagination, use the 'endCursor' from the previous response's 'pageInfo' in the 'after' parameter." Tool.Reads
      { Derived.schema = issues_wanted_jsonschema; of_json = issues_wanted_of_json } Wire.issue_page_to_json
      (fun ({ owner; repo; state; labels; _ } : issues_wanted) ->
        let* () = repository owner repo in
        let labels = Option.value ~default:[] labels in
        let kept =
          List.filter
            (fun (i : issue) ->
              (match state with Some Only_open -> i.state = Open | Some Only_closed -> i.state <> Open | Some Every_issue | None -> true)
              && List.for_all (fun l -> List.mem l i.labels) labels)
            !issues
        in
        Ok { Wire.issues = List.map issue_info kept; total_count = List.length kept; page_info = no_pages });
    Tool.typed ~name:"issue_read"
      ~about:"Get information about a specific issue in a GitHub repository: get, get_comments, get_sub_issues, get_parent or get_labels." Tool.Reads
      { Derived.schema = issue_read_jsonschema; of_json = issue_read_of_json } Fun.id
      (fun ({ owner; repo; method_; issue_number = Derived.Number.Number n; _ } : issue_read) ->
        let* () = repository owner repo in
        let as_issue = Option.map (fun i -> `Issue i) (find_issue n) in
        let* found = Option.to_result ~none:(missing "issue" (Tool.Numbered n)) (Option.fold ~none:(Option.map (fun p -> `Pull p) (find_pull n)) ~some:Option.some as_issue) in
        match (method_, found) with
        | Get, `Issue i ->
            let references = List.filter_map find_pull i.closing in
            let closed_by_pull_requests : Wire.references =
              {
                total_count = List.length references;
                references =
                  List.map
                    (fun (p : pull) : Wire.issue_reference ->
                      { number = p.number; title = p.title; state = graph_state p; url = Printf.sprintf "%s/pull/%d" site p.number; repository = full_name })
                    references;
              }
            in
            Ok (Wire.issue_to_json { (issue_info i) with has_parent = Some false; has_children = Some false; closed_by_pull_requests = Some closed_by_pull_requests })
        | Get, `Pull p -> Ok (Wire.issue_to_json (pull_as_issue p))
        | Get_comments, `Issue i -> Ok (list_to_json Wire.issue_comment_to_json (List.map (comment_json "issues" i.number) i.comments))
        | Get_comments, `Pull p -> Ok (list_to_json Wire.issue_comment_to_json (List.map (comment_json "pull" p.number) p.comments))
        | Get_labels, (`Issue { labels; _ } | `Pull { labels; _ }) ->
            Ok
              (Wire.labels_to_json Wire.label_to_json
                 {
                   labels =
                     List.filter_map
                       (fun name -> Option.map (fun (_, color, about) : Wire.label -> { name; color; description = about }) (List.find_opt (fun (l, _, _) -> l = name) world.labels))
                       labels;
                   total_count = List.length labels;
                 })
        | (Get_sub_issues | Get_parent), _ -> Ok (list_to_json unit_to_json []));
    Tool.typed ~name:"issue_write" ~about:"Create a new or update an existing issue in a GitHub repository." Tool.Changes
      { Derived.schema = issue_write_jsonschema; of_json = issue_write_of_json } Wire.created_issue_to_json
      (fun ({ owner; repo; method_; issue_number; title; body; labels; assignees; state; state_reason; _ } : issue_write) ->
        let* () = repository owner repo in
        let answer number : (Wire.created_issue, _) result = Ok { id = string_of_int (number * 7919); url = Printf.sprintf "%s/issues/%d" site number; number } in
        match method_ with
        | Create ->
            let* title = required "title" title in
            let number = 1 + List.fold_left (fun top (i : issue) -> max top i.number) (List.fold_left (fun top (p : pull) -> max top p.number) 0 !pulls) !issues in
            issues :=
              {
                number;
                title;
                author = world.me;
                state = Open;
                labels = Option.value ~default:[] labels;
                assignees = Option.value ~default:[] assignees;
                milestone = None;
                created = now ();
                body = Option.value ~default:"" body;
                comments = [];
                closing = [];
              }
              :: !issues;
            answer number
        | Update -> (
            let* (Derived.Number.Number n) = required "issue_number" issue_number in
            let state_of (current : issue_state) =
              match (state, current) with
              | Some Set_closed, Open -> Closed { by = world.me; at = now (); reason = (match state_reason with Some Not_planned_reason -> Not_planned | _ -> Completed) }
              | Some Set_open, Closed _ -> Open
              | _, state -> state
            in
            match (find_issue n, find_pull n) with
            | Some i, _ ->
                replace_issue
                  {
                    i with
                    title = Option.value ~default:i.title title;
                    body = Option.value ~default:i.body body;
                    labels = Option.value ~default:i.labels labels;
                    assignees = Option.value ~default:i.assignees assignees;
                    state = state_of i.state;
                  };
                answer n
            | None, Some p ->
                replace_pull
                  {
                    p with
                    title = Option.value ~default:p.title title;
                    body = Option.value ~default:p.body body;
                    labels = Option.value ~default:p.labels labels;
                    assignees = Option.value ~default:p.assignees assignees;
                  };
                answer n
            | None, None -> Error (missing "issue" (Tool.Numbered n))));
    Tool.typed ~name:"add_issue_comment"
      ~about:"Add a comment to a specific issue in a GitHub repository. Use this tool to add comments to pull requests as well." Tool.Changes
      { Derived.schema = issue_comment_jsonschema; of_json = issue_comment_of_json } Wire.comment_link_to_json
      (fun ({ owner; repo; issue_number = Derived.Number.Number n; body } : issue_comment) ->
        let* () = repository owner repo in
        let c = new_comment world.me body in
        let link kind : (Wire.comment_link, _) result = Ok { id = string_of_int c.id; url = Printf.sprintf "%s/%s/%d#issuecomment-%d" site kind n c.id } in
        match (find_issue n, find_pull n) with
        | Some i, _ ->
            replace_issue { i with comments = i.comments @ [ c ] };
            link "issues"
        | None, Some p ->
            replace_pull { p with comments = p.comments @ [ c ] };
            link "pull"
        | None, None -> Error (missing "issue" (Tool.Numbered n)));
    Tool.typed ~name:"search_issues" ~about:"Search for issues in GitHub repositories using issues search syntax already scoped to is:issue." Tool.Reads
      { Derived.schema = searched_jsonschema; of_json = searched_of_json } (Wire.search_results_to_json Wire.issue_to_json)
      (fun ({ query; page = at; per_page = size; _ } : searched) -> Ok (search_result (page ?at ?size (List.map issue_info (List.filter (issue_matches query) !issues)))));
    Tool.typed ~name:"list_label" ~about:"List labels from a repository." Tool.Reads { Derived.schema = labels_wanted_jsonschema; of_json = labels_wanted_of_json }
      (Wire.labels_to_json Wire.label_node_to_json)
      (fun ({ owner; repo; _ } : labels_wanted) ->
        let* () = repository owner repo in
        Ok
          {
            Wire.labels =
              List.map
                (fun (name, color, about) : Wire.label_node -> { id = "LA_" ^ String.sub (Digest.to_hex (Digest.string name)) 0 10; name; color; description = about })
                world.labels;
            total_count = List.length world.labels;
          });
    Tool.typed ~name:"list_repository_collaborators" ~about:"List collaborators of a repository." Tool.Reads
      { Derived.schema = collaborators_wanted_jsonschema; of_json = collaborators_wanted_of_json } (list_to_json Wire.collaborator_to_json)
      (fun ({ owner; repo; _ } : collaborators_wanted) ->
        let* () = repository owner repo in
        Ok (List.map (fun (login, role) : Wire.collaborator -> { login; id = Hashtbl.hash login mod 9_000_000; role_name = role }) world.collaborators));
    Tool.typed ~name:"list_pull_requests"
      ~about:"List pull requests in a GitHub repository. If the user specifies an author, then DO NOT use this tool and use the search_pull_requests tool instead."
      Tool.Reads { Derived.schema = pulls_wanted_jsonschema; of_json = pulls_wanted_of_json } (list_to_json Wire.pull_to_json)
      (fun ({ owner; repo; state; head; base; page = at; per_page = size; _ } : pulls_wanted) ->
        let* () = repository owner repo in
        let kept =
          List.filter
            (fun (p : pull) ->
              (match Option.value ~default:Open_pulls state with All_pulls -> true | Open_pulls -> pull_state p = Opened | Closed_pulls -> pull_state p = Closed)
              && Option.fold ~none:true ~some:(fun h -> p.head = h || String.ends_with ~suffix:(":" ^ p.head) h) head
              && Option.fold ~none:true ~some:(fun b -> p.base = b) base)
            !pulls
        in
        Ok (page ?at ?size (List.map pull_info kept)));
    Tool.typed ~name:"pull_request_read" ~about:"Get information on a specific pull request in a GitHub repository." Tool.Reads
      { Derived.schema = pull_read_jsonschema; of_json = pull_read_of_json } Fun.id
      (fun ({ owner; repo; method_; pull_number = Derived.Number.Number n; _ } : pull_read) ->
        let* () = repository owner repo in
        let* p = pull_of n in
        match method_ with
        | Get_pull -> Ok (Wire.pull_to_json (pull_info p))
        | Get_diff -> Ok (string_to_json (diff_of p))
        | Get_status ->
            let head = Option.fold ~none:"" ~some:(fun (c : commit) -> c.sha) (List.nth_opt (List.rev p.commits) 0) in
            let preview : Wire.pull_status list =
              match p.state with
              | Draft -> []
              | _ ->
                  [
                    {
                      state = Status_success;
                      context = "Vercel";
                      description = "Deployment has completed";
                      target_url = Printf.sprintf "https://vercel.com/taxonomy-team/taxonomy/pr-%d" p.number;
                      created_at = p.created;
                      updated_at = p.created;
                    };
                  ]
            in
            Ok
              (Wire.pull_statuses_to_json
                 { state = (match preview with [] -> Status_pending | _ -> Status_success); sha = head; total_count = List.length preview; statuses = preview })
        | Get_files ->
            Ok
              (list_to_json Wire.pull_file_to_json
                 (List.map
                    (fun (f : file) : Wire.pull_file ->
                      let plus, minus = counted f.patch in
                      {
                        filename = f.path;
                        status = (match f.change with Added -> Added_file | Modified -> Modified_file | Removed -> Removed_file | Renamed _ -> Renamed_file);
                        additions = plus;
                        deletions = minus;
                        changes = plus + minus;
                        patch = f.patch;
                        previous_filename = (match f.change with Renamed old -> Some old | _ -> None);
                      })
                    p.files))
        | Get_commits ->
            Ok
              (list_to_json Wire.pull_commit_to_json
                 (List.map
                    (fun (c : commit) : Wire.pull_commit ->
                      {
                        sha = c.sha;
                        html_url = Printf.sprintf "%s/pull/%d/commits/%s" site p.number c.sha;
                        message = c.message;
                        author = { name = c.author; email = c.author ^ "@users.noreply.github.com"; date = c.date };
                      })
                    p.commits))
        | Get_review_comments ->
            Ok (Wire.review_page_to_json { review_threads = List.map (thread_json p) p.threads; total_count = List.length p.threads; page_info = no_pages })
        | Get_reviews -> Ok (list_to_json Wire.pull_review_to_json (List.mapi (review_json p) p.reviews))
        | Get_pull_comments -> Ok (list_to_json Wire.issue_comment_to_json (List.map (comment_json "pull" p.number) p.comments))
        | Get_check_runs ->
            let found = check_runs p in
            Ok (Wire.check_runs_to_json { total_count = List.length found; check_runs = found }));
    Tool.typed ~name:"pull_request_review_write" ~about:"Create and/or submit, delete review of a pull request, or resolve and unresolve a review thread."
      Tool.Changes { Derived.schema = review_write_jsonschema; of_json = review_write_of_json } Fun.id
      (fun ({ owner; repo; method_; pull_number = Derived.Number.Number n; body; event; thread_id = wanted; _ } : review_write) ->
        let* () = repository owner repo in
        let* p = pull_of n in
        let verdict_of event =
          Result.map (function Approve -> Approved | Request_changes -> Changes_requested | Comment -> Commented) (required "event" event)
        in
        let submit verdict body comments =
          let at = now () in
          let threads = List.map (fun (id, path, line, side, said) -> { path; line; side; resolution = Unresolved; replies = [ { id; author = world.me; at; body = said } ] }) comments in
          replace_pull
            { p with reviews = p.reviews @ [ { reviewer = world.me; verdict; at; body } ]; requested = List.filter (fun r -> r <> world.me) p.requested; threads = p.threads @ threads };
          Hashtbl.remove pending p.number;
          Ok (respond ~state:(review_state verdict) ~user:(user world.me) "pull request review submitted successfully")
        in
        let toggled resolution =
          let* wanted = required "threadId" wanted in
          if List.exists (fun t -> thread_id t = wanted) p.threads then begin
            replace_pull { p with threads = List.map (fun t -> if thread_id t = wanted then { t with resolution } else t) p.threads };
            Ok (respond ~thread_id:wanted (match resolution with Resolved -> "review thread resolved successfully" | Unresolved -> "review thread unresolved successfully"))
          end
          else Error (missing "review thread" (Tool.Named wanted))
        in
        match method_ with
        | Create_review -> (
            match event with
            | None ->
                if Hashtbl.mem pending p.number then Error (failure "pending_review_exists" (Tool.Numbered p.number) "You already have a pending review on this pull request")
                else begin
                  Hashtbl.replace pending p.number (Option.value ~default:"" body, []);
                  Ok (respond "pending pull request review created successfully")
                end
            | Some _ ->
                let* verdict = verdict_of event in
                let _, comments = Option.value ~default:("", []) (Hashtbl.find_opt pending p.number) in
                submit verdict (Option.value ~default:"" body) comments)
        | Submit_pending -> (
            match Hashtbl.find_opt pending p.number with
            | None -> Error (failure "no_pending_review" (Tool.Numbered p.number) "No pending review to submit")
            | Some (started, comments) ->
                let* verdict = verdict_of event in
                submit verdict (Option.value ~default:started body) (List.rev comments))
        | Delete_pending ->
            if Hashtbl.mem pending p.number then begin
              Hashtbl.remove pending p.number;
              Ok (respond "pending pull request review deleted successfully")
            end
            else Error (failure "no_pending_review" (Tool.Numbered p.number) "No pending review to delete")
        | Resolve_thread -> toggled Resolved
        | Unresolve_thread -> toggled Unresolved);
    Tool.typed ~name:"add_comment_to_pending_review" ~about:"Add review comment to the requester's latest pending pull request review." Tool.Changes
      { Derived.schema = pending_comment_jsonschema; of_json = pending_comment_of_json } Fun.id
      (fun ({ owner; repo; pull_number = Derived.Number.Number n; path; body; line; side; _ } : pending_comment) ->
        let* () = repository owner repo in
        let* p = pull_of n in
        match Hashtbl.find_opt pending p.number with
        | None -> Error (failure "no_pending_review" (Tool.Numbered p.number) "No pending review: create one with pull_request_review_write first")
        | Some (started, comments) ->
            let side = match side with Some Before -> Left | Some After | None -> Right in
            Hashtbl.replace pending p.number (started, (next () * 100, path, Derived.Number.value ~default:1 line, side, body) :: comments);
            Ok (respond "pull request review comment successfully added to pending review"));
    Tool.typed ~name:"add_reply_to_pull_request_comment" ~about:"Add a reply to an existing pull request comment." Tool.Changes
      { Derived.schema = reply_jsonschema; of_json = reply_of_json } Wire.review_comment_link_to_json
      (fun ({ owner; repo; comment_id = Derived.Number.Number id; body; _ } : reply) ->
        let* () = repository owner repo in
        match List.find_opt (fun (p : pull) -> List.exists (fun (t : thread) -> List.exists (fun (c : comment) -> c.id = id) t.replies) p.threads) !pulls with
        | None -> Error (missing "comment" (Tool.Numbered id))
        | Some p ->
            let c = new_comment world.me body in
            replace_pull { p with threads = List.map (fun (t : thread) -> if List.exists (fun (r : comment) -> r.id = id) t.replies then { t with replies = t.replies @ [ c ] } else t) p.threads };
            Ok { Wire.id = c.id; url = Printf.sprintf "%s/pull/%d#discussion_r%d" site p.number c.id });
    Tool.typed ~name:"merge_pull_request" ~about:"Merge a pull request in a GitHub repository." Tool.Changes { Derived.schema = merge_jsonschema; of_json = merge_of_json }
      Wire.merged_pull_to_json
      (fun ({ owner; repo; pull_number = Derived.Number.Number n; merge_method; commit_title; _ } : merge) ->
        let* () = repository owner repo in
        let* p = pull_of n in
        match mergeable p with
        | Clean ->
            let at = now () in
            let title =
              Option.value
                ~default:
                  (match Option.value ~default:Merge merge_method with
                  | Squash -> Printf.sprintf "%s (#%d)" p.title p.number
                  | Merge | Rebase -> Printf.sprintf "Merge pull request #%d from %s/%s" p.number owner_name p.head)
                commit_title
            in
            let merged = { sha = sha (title ^ at); message = title; author = world.me; date = at; files = List.map (fun (f : file) -> f.path) p.files } in
            commits := merged :: !commits;
            branches := List.map (fun (name, head, protection) -> if name = p.base then (name, merged.sha, protection) else (name, head, protection)) !branches;
            replace_pull { p with state = Merged { by = world.me; at } };
            List.iter (fun (i : issue) -> if List.mem p.number i.closing && i.state = Open then replace_issue { i with state = Closed { by = world.me; at; reason = Completed } }) !issues;
            Ok { Wire.sha = merged.sha; merged = true; message = "Pull Request successfully merged" }
        | (Unready | Unknown | Blocked) as state ->
            Error (failure "not_mergeable" (Tool.Described (Wire.unmergeable_to_json { pull_number = p.number; mergeable_state = state })) "Pull Request is not mergeable"));
    Tool.typed ~name:"create_pull_request" ~about:"Create a new pull request in a GitHub repository." Tool.Changes
      { Derived.schema = pull_create_jsonschema; of_json = pull_create_of_json } Wire.created_issue_to_json
      (fun ({ owner; repo; title; head; base; body; draft; reviewers; _ } : pull_create) ->
        let* () = repository owner repo in
        if List.exists (fun (p : pull) -> p.head = head && pull_state p = Opened) !pulls then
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
              state = Derived.Flag.fold ~on:Draft ~off:Ready draft;
              head;
              base;
              labels = [];
              assignees = [ world.me ];
              requested = Option.value ~default:[] reviewers;
              milestone = None;
              created = now ();
              body = Option.value ~default:"" body;
              commits = local_commits;
              files = local_files;
              reviews = [];
              threads = [];
              comments = [];
            }
            :: !pulls;
          if not (List.exists (fun (name, _, _) -> name = head) !branches) then branches := !branches @ [ (head, sha head, `Open) ];
          Ok { Wire.id = string_of_int (number * 7919); url = Printf.sprintf "%s/pull/%d" site number; number });
    Tool.typed ~name:"update_pull_request" ~about:"Update an existing pull request in a GitHub repository." Tool.Changes
      { Derived.schema = pull_update_jsonschema; of_json = pull_update_of_json } Wire.pull_to_json
      (fun ({ owner; repo; pull_number = Derived.Number.Number n; title; body; state; draft; base; reviewers } : pull_update) ->
        let* () = repository owner repo in
        let* p = pull_of n in
        let state =
          match (state, draft, p.state) with
          | Some Set_closed, _, (Draft | Ready) -> Shut (now ())
          | Some Set_open, _, Shut _ -> Ready
          | _, Some Derived.Flag.Off, Draft -> Ready
          | _, Some Derived.Flag.On, Ready -> Draft
          | _, _, state -> state
        in
        let updated =
          {
            p with
            title = Option.value ~default:p.title title;
            body = Option.value ~default:p.body body;
            base = Option.value ~default:p.base base;
            requested = List.sort_uniq compare (p.requested @ Option.value ~default:[] reviewers);
            state;
          }
        in
        replace_pull updated;
        Ok (pull_info updated));
    Tool.typed ~name:"search_pull_requests" ~about:"Search for pull requests in GitHub repositories using issues search syntax already scoped to is:pr." Tool.Reads
      { Derived.schema = pulls_searched_jsonschema; of_json = pulls_searched_of_json } (Wire.search_results_to_json Wire.issue_to_json)
      (fun ({ query; page = at; per_page = size; _ } : pulls_searched) -> Ok (search_result (page ?at ?size (List.map pull_as_issue (List.filter (pull_matches query) !pulls)))));
    Tool.typed ~name:"search_code" ~about:"Fast and precise code search across ALL GitHub repositories using GitHub's native search engine." Tool.Reads
      { Derived.schema = code_searched_jsonschema; of_json = code_searched_of_json } (Wire.search_results_to_json Wire.code_match_to_json)
      (fun ({ query; page = at; per_page = size; _ } : code_searched) ->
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
                 (page ?at ?size
                    (List.map
                       (fun path : Wire.code_match ->
                         let lines = List.filter_map (fun (p, line) -> if p = path then Some line else None) hits in
                         {
                           name = Filename.basename path;
                           path;
                           sha = String.trim (Option.value ~default:"" (git [ "rev-parse"; "HEAD:" ^ path ]));
                           repository = full_name;
                           text_matches =
                             [ { fragment = String.concat "\n" (List.filteri (fun i _ -> i < 3) lines); matches = List.map (fun text : Wire.matched_term -> { text }) words } ];
                         })
                       files))));
    Tool.typed ~name:"actions_list" ~about:"List GitHub Actions workflows, workflow runs, jobs of a run, or artifacts of a run." Tool.Reads
      { Derived.schema = actions_list_jsonschema; of_json = actions_list_of_json } Fun.id
      (fun ({ owner; repo; method_; resource_id; workflow_runs_filter; page = at; per_page = size; _ } : actions_list) ->
        let* () = repository owner repo in
        let resource = Option.map (fun (Resource.Resource named) -> named) resource_id in
        let run_of_resource () =
          let* id = required "resource_id" (Option.bind resource int_of_string_opt) in
          Option.to_result ~none:(missing "workflow run" (Tool.Numbered id)) (run_by id)
        in
        match method_ with
        | List_workflows ->
            Ok
              (Wire.workflows_to_json
                 {
                   total_count = List.length world.workflows;
                   workflows =
                     List.map
                       (fun (w : workflow) : Wire.workflow_details ->
                         {
                           id = w.id;
                           name = w.name;
                           path = w.path;
                           state = Active;
                           html_url = site ^ "/actions/workflows/" ^ Filename.basename w.path;
                           created_at = "2023-02-01T10:00:00Z";
                           updated_at = "2026-11-01T10:00:00Z";
                         })
                       world.workflows;
                 })
        | List_workflow_runs ->
            let ({ actor; branch; event; status } : runs_filter) = Option.value ~default:({ actor = None; branch = None; event = None; status = None } : runs_filter) workflow_runs_filter in
            let workflow =
              Option.bind resource (fun given ->
                  List.find_map (fun (w : workflow) -> if string_of_int w.id = given || Filename.basename w.path = given || w.name = given then Some w.id else None) world.workflows)
            in
            let kept =
              List.filter
                (fun (r : run) ->
                  Option.fold ~none:true ~some:(fun id -> r.workflow = id) workflow
                  && Option.fold ~none:true ~some:(fun b -> r.branch = b) branch
                  && Option.fold ~none:true ~some:(fun a -> r.actor = a) actor
                  && Option.fold ~none:true ~some:(fun e -> r.event = e) event
                  && Option.fold ~none:true
                       ~some:(fun s ->
                         match (s, r.progress) with
                         | Queued_runs, Queued | Running_runs, In_progress | Completed_runs, Completed _ -> true
                         | Succeeded_runs, Completed Success | Failed_runs, Completed Failure | Cancelled_runs, Completed Cancelled -> true
                         | _ -> false)
                       status)
                !runs
            in
            Ok (Wire.workflow_runs_to_json { total_count = List.length kept; workflow_runs = page ?at ?size (List.map run_json kept) })
        | List_workflow_jobs ->
            let* r = run_of_resource () in
            let kept = List.filter (fun (job : job) -> job.run = r.id) !jobs in
            Ok (Wire.jobs_to_json { total_count = List.length kept; jobs = List.map job_info kept })
        | List_workflow_run_artifacts ->
            let* r = run_of_resource () in
            let kept = List.filter (fun (a : artifact) -> a.run = r.id) world.artifacts in
            Ok
              (Wire.artifacts_to_json
                 {
                   total_count = List.length kept;
                   artifacts =
                     List.map
                       (fun (a : artifact) : Wire.artifact ->
                         {
                           id = a.id;
                           name = a.name;
                           size_in_bytes = a.bytes;
                           expired = false;
                           created_at = r.started;
                           expires_at = iso_of (epoch_of r.started + (90 * 86400));
                           archive_download_url = Printf.sprintf "%s/actions/artifacts/%d/zip" api a.id;
                           workflow_run = { id = r.id; head_branch = r.branch; head_sha = r.sha };
                         })
                       kept;
                 }));
    Tool.typed ~name:"actions_get"
      ~about:"Get details about specific GitHub Actions resources: a workflow, a run, a job, a run's usage, an artifact's download URL, or a run's logs URL." Tool.Reads
      { Derived.schema = actions_get_jsonschema; of_json = actions_get_of_json } Fun.id
      (fun ({ owner; repo; method_; resource_id = Resource.Resource resource } : actions_get) ->
        let* () = repository owner repo in
        let id = Option.value ~default:0 (int_of_string_opt resource) in
        let run () = Option.to_result ~none:(missing "workflow run" (Tool.Numbered id)) (run_by id) in
        match method_ with
        | Get_workflow ->
            Option.to_result ~none:(missing "workflow" (Tool.Named resource))
              (Option.map
                 (fun (w : workflow) -> Wire.workflow_to_json { id = w.id; name = w.name; path = w.path; state = Active })
                 (List.find_opt (fun (w : workflow) -> w.id = id || Filename.basename w.path = resource) world.workflows))
        | Get_workflow_run -> Result.map (fun r -> Wire.run_to_json (run_json r)) (run ())
        | Get_workflow_job ->
            Option.to_result ~none:(missing "job" (Tool.Numbered id)) (Option.map (fun job -> Wire.job_to_json (job_info job)) (List.find_opt (fun (j : job) -> j.id = id) !jobs))
        | Get_workflow_run_usage ->
            let* r = run () in
            let total = List.fold_left (fun t (j : job) -> if j.run = r.id then t + List.fold_left (fun s (st : step) -> s + st.seconds) 0 j.steps else t) 0 !jobs in
            Ok
              (Wire.run_cost_to_json
                 { billable = { ubuntu = { total_ms = total * 1000; jobs = List.length (List.filter (fun (j : job) -> j.run = r.id) !jobs) } }; run_duration_ms = total * 1000 })
        | Download_workflow_run_artifact ->
            Option.to_result ~none:(missing "artifact" (Tool.Numbered id))
              (Option.map
                 (fun (a : artifact) ->
                   Wire.artifact_url_to_json
                     {
                       artifact_id = a.id;
                       download_url = Printf.sprintf "https://pipelines.actions.githubusercontent.com/%s/artifacts/%d.zip" repo_name a.id;
                       message = "Artifact is available for download";
                       note = "The URL expires after a short time";
                     })
                 (List.find_opt (fun (a : artifact) -> a.id = id) world.artifacts))
        | Get_workflow_run_logs_url ->
            let* r = run () in
            Ok (Wire.run_logs_to_json { logs_url = Printf.sprintf "%s/actions/runs/%d/logs" api r.id; message = "Workflow run logs are available for download" }));
    Tool.typed ~name:"actions_run_trigger"
      ~about:"Trigger GitHub Actions workflow operations: run a workflow, re-run a run or its failed jobs, cancel a run, delete a run's logs." Tool.Changes
      { Derived.schema = actions_trigger_jsonschema; of_json = actions_trigger_of_json } Fun.id
      (fun ({ owner; repo; method_; run_id; workflow_id; ref_; _ } : actions_trigger) ->
        let* () = repository owner repo in
        let operated r message = Ok (Wire.run_accepted_to_json { message; run_id = r; status = Accepted; status_code = 201 }) in
        let run_given () =
          let* (Derived.Number.Number id) = required "run_id" run_id in
          Option.to_result ~none:(missing "workflow run" (Tool.Numbered id)) (run_by id)
        in
        match method_ with
        | Run_workflow ->
            let* wanted = required "workflow_id" workflow_id in
            let* reference = required "ref" ref_ in
            let* w =
              Option.to_result ~none:(missing "workflow" (Tool.Named wanted))
                (List.find_opt (fun (w : workflow) -> string_of_int w.id = wanted || Filename.basename w.path = wanted || w.name = wanted) world.workflows)
            in
            let id = 4200 + next () in
            let number = 1 + List.fold_left (fun top (r : run) -> if r.workflow = w.id then max top r.number else top) 0 !runs in
            runs :=
              { id; workflow = w.id; number; title = w.name; branch = reference; sha = sha (reference ^ string_of_int id); event = "workflow_dispatch"; actor = world.me; started = now (); progress = Queued; pull = None }
              :: !runs;
            Ok (Wire.run_queued_to_json { message = "Workflow run has been queued"; workflow_id = wanted; ref_ = reference; status = Waiting; status_code = 204 })
        | Rerun_workflow_run -> (
            let* r = run_given () in
            match r.progress with
            | Completed _ ->
                rerun `Every_job r;
                operated r.id "Workflow run has been queued for re-run"
            | Queued | In_progress -> Error (failure "not_rerunnable" (Tool.Numbered r.id) "This workflow run cannot be re-run while it is running"))
        | Rerun_failed_jobs -> (
            let* r = run_given () in
            match r.progress with
            | Completed (Failure | Cancelled) ->
                rerun `Failed_jobs r;
                operated r.id "Failed jobs have been queued for re-run"
            | _ -> Error (failure "no_failed_jobs" (Tool.Numbered r.id) "This workflow run has no failed jobs"))
        | Cancel_workflow_run -> (
            let* r = run_given () in
            match r.progress with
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
        | Delete_workflow_run_logs ->
            let* r = run_given () in
            operated r.id "Workflow run logs have been deleted");
    Tool.typed ~name:"get_job_logs" ~about:"Download logs for a specific workflow job or efficiently get all failed job logs for a workflow run." Tool.Reads
      { Derived.schema = job_logs_jsonschema; of_json = job_logs_of_json } Fun.id
      (fun ({ owner; repo; job_id; run_id; failed_only; return_content; tail_lines } : job_logs) ->
        let* () = repository owner repo in
        let form = Derived.Flag.fold ~on:`Content ~off:`Urls return_content in
        let tail text =
          Option.fold ~none:text
            ~some:(fun (Derived.Number.Number n) ->
              let all = String.split_on_char '\n' text in
              String.concat "\n" (List.filteri (fun i _ -> i >= List.length all - n) all))
            tail_lines
        in
        let in_content (job : job) : Wire.job_log_content =
          let full = log_of job in
          { job_id = job.id; job_name = job.name; logs_content = tail full; message = "Job logs content retrieved successfully"; original_length = List.length (String.split_on_char '\n' full) }
        in
        let as_url (job : job) : Wire.job_log_url =
          { job_id = job.id; job_name = job.name; logs_url = Printf.sprintf "%s/actions/jobs/%d/logs" api job.id; message = "Job logs are available for download"; note = "The URL expires after a short time" }
        in
        let one job = match form with `Content -> Wire.job_log_content_to_json (in_content job) | `Urls -> Wire.job_log_url_to_json (as_url job) in
        match (Option.map (fun (Derived.Number.Number id) -> id) job_id, Derived.Flag.fold ~on:`Failed_only ~off:`One_job failed_only, Option.map (fun (Derived.Number.Number id) -> id) run_id) with
        | Some id, _, _ -> Option.to_result ~none:(missing "job" (Tool.Numbered id)) (Option.map one (List.find_opt (fun (j : job) -> j.id = id) !jobs))
        | None, `Failed_only, Some r ->
            let all = List.filter (fun (j : job) -> j.run = r) !jobs in
            let failed = List.filter (fun j -> match job_progress j with Completed Failure -> true | _ -> false) all in
            let failed_jobs logs : _ Wire.failed_jobs =
              {
                failed_jobs = List.length failed;
                logs;
                message = Printf.sprintf "Retrieved logs for %d failed jobs" (List.length failed);
                run_id = r;
                total_jobs = List.length all;
                return_format = { content = form = `Content; urls = form = `Urls };
              }
            in
            Ok
              (match form with
              | `Content -> Wire.failed_jobs_to_json Wire.job_log_content_to_json (failed_jobs (List.map in_content failed))
              | `Urls -> Wire.failed_jobs_to_json Wire.job_log_url_to_json (failed_jobs (List.map as_url failed)))
        | None, `Failed_only, None -> Error (failure "missing_argument" (Tool.Named "run_id") "run_id is required when failed_only is true")
        | None, `One_job, _ -> Error (failure "missing_argument" (Tool.Named "job_id") "job_id is required when failed_only is false"));
    Tool.typed ~name:"list_notifications"
      ~about:
        "Lists all GitHub notifications for the authenticated user, including unread notifications, mentions, review requests, assignments, and updates on issues or pull requests."
      Tool.Reads { Derived.schema = notifications_wanted_jsonschema; of_json = notifications_wanted_of_json } (list_to_json Wire.notification_to_json)
      (fun ({ filter; page = at; per_page = size; _ } : notifications_wanted) ->
        let kept =
          match filter with
          | Some Include_read_notifications -> !notifications
          | Some Only_participating ->
              List.filter (fun (n : notification) -> n.unread = `Unread && List.mem n.reason [ "mention"; "review_requested"; "author"; "assign"; "comment" ]) !notifications
          | Some Default | None -> List.filter (fun (n : notification) -> n.unread = `Unread) !notifications
        in
        Ok (page ?at ?size (List.map notification_json kept)));
    Tool.typed ~name:"get_notification_details" ~about:"Get detailed information for a specific GitHub notification." Tool.Reads
      { Derived.schema = notification_wanted_jsonschema; of_json = notification_wanted_of_json } Wire.notification_to_json
      (fun ({ notification_id = id } : notification_wanted) ->
        Option.to_result ~none:(missing "notification" (Tool.Named id)) (Option.map notification_json (List.find_opt (fun (n : notification) -> n.thread = id) !notifications)));
    Tool.typed ~name:"dismiss_notification" ~about:"Dismiss a notification by marking it as read or done." Tool.Changes
      { Derived.schema = dismissed_jsonschema; of_json = dismissed_of_json } Fun.id
      (fun ({ thread_id = id; state } : dismissed) ->
        if not (List.exists (fun (n : notification) -> n.thread = id) !notifications) then Error (missing "notification" (Tool.Named id))
        else begin
          (match state with
          | Gone -> notifications := List.filter (fun (n : notification) -> n.thread <> id) !notifications
          | Read -> notifications := List.map (fun (n : notification) -> if n.thread = id then { n with unread = `Read } else n) !notifications);
          Ok (respond (Printf.sprintf "Notification marked as %s" (string_of_json (dismissal_to_json state))))
        end);
    Tool.typed ~name:"mark_all_notifications_read" ~about:"Mark all notifications as read." Tool.Changes
      { Derived.schema = all_read_jsonschema; of_json = all_read_of_json } Fun.id
      (fun (_ : all_read) ->
        notifications := List.map (fun (n : notification) -> { n with unread = `Read }) !notifications;
        Ok (respond "All notifications marked as read"));
    Tool.typed ~name:"list_discussion_categories" ~about:"List discussion categories with their id and name, for a repository or organisation." Tool.Reads
      { Derived.schema = categories_wanted_jsonschema; of_json = categories_wanted_of_json } Wire.discussion_categories_to_json
      (fun (_ : categories_wanted) ->
        Ok
          {
            Wire.categories = List.map (fun name : Wire.discussion_category -> { id = "DIC_" ^ String.sub (Digest.to_hex (Digest.string name)) 0 8; name }) world.categories;
            page_info = no_pages;
            total_count = List.length world.categories;
          });
    Tool.typed ~name:"list_discussions" ~about:"List discussions for a repository or organisation." Tool.Reads
      { Derived.schema = discussions_wanted_jsonschema; of_json = discussions_wanted_of_json } Wire.discussions_to_json
      (fun ({ category; _ } : discussions_wanted) ->
        let kept =
          List.filter
            (fun (d : discussion) -> Option.fold ~none:true ~some:(fun c -> c = d.category || c = "DIC_" ^ String.sub (Digest.to_hex (Digest.string d.category)) 0 8) category)
            !discussions
        in
        Ok
          {
            Wire.discussions =
              List.map
                (fun (d : discussion) : Wire.discussion_row ->
                  let updated = List.fold_left (fun at (a : answer) -> List.fold_left (fun at (c : comment) -> max at c.at) (max at a.said.at) a.replies) d.created d.answers in
                  { number = d.number; title = d.title; html_url = Printf.sprintf "%s/discussions/%d" site d.number; created_at = d.created; updated_at = updated; author = d.author; category = d.category })
                kept;
            page_info = no_pages;
            total_count = List.length kept;
          });
    Tool.typed ~name:"get_discussion" ~about:"Get a specific discussion by ID." Tool.Reads
      { Derived.schema = discussion_wanted_jsonschema; of_json = discussion_wanted_of_json } Wire.discussion_to_json
      (fun ({ owner; repo; discussion_number = Derived.Number.Number n } : discussion_wanted) ->
        let* () = repository owner repo in
        Option.to_result ~none:(missing "discussion" (Tool.Numbered n))
          (Option.map
             (fun (d : discussion) : Wire.discussion ->
               {
                 number = d.number;
                 title = d.title;
                 body = d.body;
                 html_url = Printf.sprintf "%s/discussions/%d" site d.number;
                 closed = false;
                 is_answered = List.exists (fun (a : answer) -> a.chosen = `Answer) d.answers;
                 created_at = d.created;
                 category = { name = d.category };
                 author = d.author;
               })
             (List.find_opt (fun (d : discussion) -> d.number = n) !discussions)));
    Tool.typed ~name:"get_discussion_comments" ~about:"Get comments from a discussion." Tool.Reads
      { Derived.schema = discussion_comments_wanted_jsonschema; of_json = discussion_comments_wanted_of_json } Wire.discussion_comments_to_json
      (fun ({ owner; repo; discussion_number = Derived.Number.Number n; include_replies; _ } : discussion_comments_wanted) ->
        let* () = repository owner repo in
        let node (c : comment) = "DC_kwDO" ^ string_of_int c.id in
        let replied (a : answer) =
          Derived.Flag.fold
            ~on:(Some (List.map (fun (c : comment) : Wire.discussion_reply -> { id = node c; body = c.body; author = c.author; created_at = c.at }) a.replies))
            ~off:None include_replies
        in
        Option.to_result ~none:(missing "discussion" (Tool.Numbered n))
          (Option.map
             (fun (d : discussion) : Wire.discussion_comments ->
               {
                 comments =
                   List.map
                     (fun (a : answer) : Wire.discussion_answer ->
                       {
                         id = node a.said;
                         body = a.said.body;
                         is_answer = a.chosen = `Answer;
                         author = a.said.author;
                         created_at = a.said.at;
                         reply_total_count = List.length a.replies;
                         replies = replied a;
                       })
                     d.answers;
                 page_info = no_pages;
                 total_count = List.length d.answers;
               })
             (List.find_opt (fun (d : discussion) -> d.number = n) !discussions)));
    Tool.typed ~name:"discussion_comment_write" ~about:"Add, reply to, update or delete a discussion comment, or mark one as the answer." Tool.Changes
      { Derived.schema = discussion_write_jsonschema; of_json = discussion_write_of_json } Fun.id
      (fun ({ method_; owner; repo; discussion_number; body; comment_node_id } : discussion_write) ->
        let node (c : comment) = "DC_kwDO" ^ string_of_int c.id in
        match method_ with
        | Add ->
            let* owner = required "owner" owner in
            let* repo = required "repo" repo in
            let* () = repository owner repo in
            let* (Derived.Number.Number n) = required "discussionNumber" discussion_number in
            let* body = required "body" body in
            let* d = Option.to_result ~none:(missing "discussion" (Tool.Numbered n)) (List.find_opt (fun (d : discussion) -> d.number = n) !discussions) in
            let c = new_comment world.me body in
            discussions := List.map (fun (x : discussion) -> if x.number = d.number then { x with answers = x.answers @ [ { said = c; chosen = `Reply; replies = [] } ] } else x) !discussions;
            Ok (Wire.comment_link_to_json { id = node c; url = Printf.sprintf "%s/discussions/%d#discussioncomment-%d" site n c.id })
        | Reply ->
            let* parent = required "commentNodeID" comment_node_id in
            let* body = required "body" body in
            let c = new_comment world.me body in
            if List.exists (fun (d : discussion) -> List.exists (fun (a : answer) -> node a.said = parent) d.answers) !discussions then begin
              discussions :=
                List.map (fun (d : discussion) -> { d with answers = List.map (fun (a : answer) -> if node a.said = parent then { a with replies = a.replies @ [ c ] } else a) d.answers }) !discussions;
              Ok (Wire.comment_node_to_json { id = node c })
            end
            else Error (missing "discussion comment" (Tool.Named parent))
        | (Mark_answer | Unmark_answer) as chosen ->
            let* target = required "commentNodeID" comment_node_id in
            let chosen = match chosen with Mark_answer -> `Answer | Unmark_answer | Add | Reply | Update_comment | Delete_comment -> `Reply in
            discussions := List.map (fun (d : discussion) -> { d with answers = List.map (fun (a : answer) -> if node a.said = target then { a with chosen } else a) d.answers }) !discussions;
            Ok (respond "discussion answer updated")
        | (Update_comment | Delete_comment) as other ->
            let named = string_of_json (discussion_writing_to_json other) in
            Error (failure "unknown_method" (Tool.Named named) ("Unknown method " ^ named)));
    Tool.typed ~name:"projects_list" ~about:"List GitHub Projects resources: projects, a project's fields, items, views or status updates." Tool.Reads
      { Derived.schema = projects_list_jsonschema; of_json = projects_list_of_json } Fun.id
      (fun ({ method_; owner; project_number; _ } : projects_list) ->
        let project = world.project in
        let page_info : Wire.page_cursors = { has_next_page = false; has_previous_page = false; next_cursor = ""; prev_cursor = "" } in
        if String.lowercase_ascii owner <> String.lowercase_ascii owner_name then Error (missing "owner" (Tool.Named owner))
        else
          match method_ with
          | List_projects ->
              Ok
                (Wire.projects_to_json
                   {
                     method_;
                     projects =
                       [
                         {
                           id = 7701;
                           node_id = "PVT_kwDO7701";
                           title = project.title;
                           short_description = project.about;
                           number = project.number;
                           public = true;
                           owner_type = Organization;
                           owner = user owner_name;
                           created_at = "2026-10-25T09:00:00Z";
                           updated_at = "2026-11-18T09:52:00Z";
                         };
                       ];
                     page_info;
                   })
          | List_project_fields ->
              let select id name options : Wire.select_field = { id; name; data_type = Single_select; options = List.map option_json options } in
              Ok
                (Wire.project_fields_to_json
                   { method_; fields = ({ id = 101; name = "Title"; data_type = Title_field }, select 102 "Status" project.statuses, select 103 "Priority" project.priorities); page_info })
          | List_project_items ->
              let* (Derived.Number.Number n) = required "project_number" project_number in
              if n <> project.number then Error (missing "project" (Tool.Numbered n))
              else Ok (Wire.project_items_to_json { method_; items = List.filter_map card_json !cards; page_info })
          | List_project_views ->
              Ok
                (Wire.project_views_to_json
                   { method_; views = [ { id = "PVTV_board"; number = 1; name = "Board"; layout = Board; filter = ""; visible_fields = [ 101; 102; 103 ] } ]; page_info })
          | List_project_status_updates -> Ok (Wire.project_updates_to_json { method_; status_updates = []; page_info }));
    Tool.typed ~name:"projects_write" ~about:"Manage GitHub Projects: update a project item's field, add or delete items." Tool.Changes
      { Derived.schema = projects_write_jsonschema; of_json = projects_write_of_json } Fun.id
      (fun ({ method_; item_id; updated_field; issue_number; pull_request_number; _ } : projects_write) ->
        match method_ with
        | Update_project_item ->
            let* (Derived.Number.Number item) = required "item_id" item_id in
            let name = Option.value ~default:"" (Option.bind updated_field (fun (field : updated_field) -> field.name)) in
            let* (Chosen.Chosen value) =
              Option.to_result ~none:(failure "missing_argument" (Tool.Named "updated_field") "updated_field needs a value")
                (Option.bind updated_field (fun (field : updated_field) -> field.value))
            in
            let* card = Option.to_result ~none:(missing "project item" (Tool.Numbered item)) (List.find_opt (fun (c : card) -> c.item = item) !cards) in
            let* updated =
              match String.lowercase_ascii name with
              | "status" when List.mem value world.project.statuses -> Ok { card with status = value }
              | "priority" when List.mem value world.project.priorities -> Ok { card with priority = value }
              | _ -> Error (failure "invalid_field_value" (Tool.Described (Wire.invalid_option_to_json { field = name; value })) "No such field option")
            in
            cards := List.map (fun (c : card) -> if c.item = item then updated else c) !cards;
            Option.to_result ~none:(missing "project item" (Tool.Numbered item)) (Option.map Wire.project_card_to_json (card_json updated))
        | Add_project_item ->
            let* content =
              match (issue_number, pull_request_number) with
              | Some (Derived.Number.Number n), _ -> Ok (Issue n)
              | None, Some (Derived.Number.Number n) -> Ok (Pull n)
              | None, None -> Error (failure "missing_argument" (Tool.Named "issue_number") "Missing issue_number or pull_request_number")
            in
            let card = { item = 30000 + next (); content; status = List.hd world.project.statuses; priority = List.nth world.project.priorities (List.length world.project.priorities - 1) } in
            cards := !cards @ [ card ];
            Option.to_result ~none:(missing "item" Tool.Nothing) (Option.map Wire.project_card_to_json (card_json card))
        | Delete_project_item ->
            let* (Derived.Number.Number item) = required "item_id" item_id in
            cards := List.filter (fun (c : card) -> c.item <> item) !cards;
            Ok (respond "project item deleted"));
  ]

let servers ~root (world : World.t) = [ ("github", fun () -> tools ~root world.World.github) ]
