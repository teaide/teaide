open Jsonkit.Primitives

module Wire = struct
  type geo = {
    country_code : unit; [@key "countryCode"]
    city : string;
    region : unit;
  }
  [@@deriving to_json]

  type tag = {
    key : string;
    value : string;
  }
  [@@deriving to_json]

  type issue_summary = {
    short_id : string; [@key "shortId"]
    title : string;
    url : string;
    status : string;
    substatus : Derived.Foreign.t;
    issue_category : string; [@key "issueCategory"]
    occurrences : int;
    users_impacted : int; [@key "usersImpacted"]
    assigned_to : string option; [@key "assignedTo"]
    assignee_email : string option; [@key "assigneeEmail"]
    reporter : unit;
    first_seen : string; [@key "firstSeen"]
    last_seen : string; [@key "lastSeen"]
    culprit : string;
    seer_actionability : string; [@key "seerActionability"]
    project_slug : string; [@key "projectSlug"]
  }
  [@@deriving to_json]

  type suspect = {
    id : string;
    message : string;
    author : string;
    date_created : string; [@key "dateCreated"]
  }
  [@@deriving to_json]

  type release_summary = {
    id : string;
    environment : string;
    date_started : string; [@key "dateStarted"]
    date_finished : string; [@key "dateFinished"]
    name : string;
    url : unit;
  }
  [@@deriving to_json]

  type activity_entry = {
    id : string;
    type_ : string; [@key "type"]
    author : string;
    date_created : string; [@key "dateCreated"]
    comment_id : Derived.Foreign.t; [@key "commentId"]
    text : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type viewer = {
    id : string;
    name : string;
    email : string;
  }
  [@@deriving to_json]

  type organizations = {
    organizations : Derived.Foreign.t;
    has_more : bool; [@key "hasMore"]
    next_cursor : unit; [@key "nextCursor"]
  }
  [@@deriving to_json]

  type site = {
    slug : string;
    web_url : string; [@key "webUrl"]
    region_url : string; [@key "regionUrl"]
  }
  [@@deriving to_json]

  type projects = {
    projects : Derived.Foreign.t;
    has_more : bool; [@key "hasMore"]
    next_cursor : unit; [@key "nextCursor"]
  }
  [@@deriving to_json]

  type project = {
    slug : string;
  }
  [@@deriving to_json]

  type teams = {
    teams : Derived.Foreign.t;
    has_more : bool; [@key "hasMore"]
    next_cursor : unit; [@key "nextCursor"]
  }
  [@@deriving to_json]

  type team = {
    slug : string;
    id : string;
  }
  [@@deriving to_json]

  type issue_query = {
    query : string;
    sort : string;
    period : string;
    project_slug_or_id : string option; [@key "projectSlugOrId"]
  }
  [@@deriving to_json]

  type issue = {
    short_id : string; [@key "shortId"]
    title : string;
    culprit : string;
    first_seen : string; [@key "firstSeen"]
    last_seen : string; [@key "lastSeen"]
    occurrences : int;
    users_impacted : int; [@key "usersImpacted"]
    status : string;
    substatus : Derived.Foreign.t;
    assigned_to : string option; [@key "assignedTo"]
    issue_type : string; [@key "issueType"]
    issue_category : string; [@key "issueCategory"]
    seer_actionability : string; [@key "seerActionability"]
    platform : string;
    project : string;
    url : string;
    location : unit;
    query_pattern : unit; [@key "queryPattern"]
  }
  [@@deriving to_json]

  type related = {
    issues : Derived.Foreign.t;
    unavailable_types : Derived.Foreign.t; [@key "unavailableTypes"]
  }
  [@@deriving to_json]

  type related_issue = {
    short_id : string; [@key "shortId"]
    title : string;
    status : string;
    project : string;
    relations : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type mechanism = {
    type_ : string; [@key "type"]
    handled : bool;
  }
  [@@deriving to_json]

  type stacktrace = {
    frames : Derived.Foreign.t;
    frames_omitted : unit; [@key "framesOmitted"]
  }
  [@@deriving to_json]

  type stack_frame = {
    filename : string;
    function_ : string; [@key "function"]
    line_no : int; [@key "lineNo"]
    col_no : int; [@key "colNo"]
    in_app : bool; [@key "inApp"]
    context_line : string; [@key "contextLine"]
    pre_context : Derived.Foreign.t; [@key "preContext"]
    post_context : Derived.Foreign.t; [@key "postContext"]
  }
  [@@deriving to_json]

  type http_request = {
    method_ : string; [@key "method"]
    url : string;
  }
  [@@deriving to_json]

  type analysis = {
    status : string;
    root_cause : string; [@key "rootCause"]
    solution : unit;
    failure_reason : unit; [@key "failureReason"]
  }
  [@@deriving to_json]

  type code_location = {
    repository : unit;
    path : string;
    line : int;
    url : string;
  }
  [@@deriving to_json]

  type suspect_commit = {
    id : string;
    message : string;
    author : string;
    suspect_commit_type : string; [@key "suspectCommitType"]
  }
  [@@deriving to_json]

  type external_issue = {
    service_type : string; [@key "serviceType"]
    display_name : string; [@key "displayName"]
    web_url : string; [@key "webUrl"]
  }
  [@@deriving to_json]

  type event_range = {
    stats_period : string; [@key "statsPeriod"]
    start : unit;
    end_ : unit; [@key "end"]
  }
  [@@deriving to_json]

  type event_summary = {
    id : string;
    url : string;
    event_type : string; [@key "eventType"]
    title : string;
    message : unit;
    culprit : string;
    location : Derived.Foreign.t;
    platform : string;
    date_created : string; [@key "dateCreated"]
    user : Derived.Foreign.t;
    tags : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type tag_details = {
    key : string;
    name : string;
    total_values : int; [@key "totalValues"]
    top_values : Derived.Foreign.t; [@key "topValues"]
  }
  [@@deriving to_json]

  type tag_value = {
    value : string;
    count : int;
    first_seen : string; [@key "firstSeen"]
    last_seen : string; [@key "lastSeen"]
  }
  [@@deriving to_json]

  type activity = {
    organization_slug : string; [@key "organizationSlug"]
    issue_id : string; [@key "issueId"]
    issue_url : string; [@key "issueUrl"]
    activity : Derived.Foreign.t;
    comments : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type note = {
    id : string;
    type_ : string; [@key "type"]
    author : string;
    date_created : string; [@key "dateCreated"]
    text : string;
  }
  [@@deriving to_json]

  type difference = {
    from_ : Derived.Foreign.t; [@key "from"]
    to_ : Derived.Foreign.t; [@key "to"]
  }
  [@@deriving to_json]

  type changes = {
    status : Derived.Foreign.t;
    ignore_behavior : Derived.Foreign.t; [@key "ignoreBehavior"]
    assigned_to : Derived.Foreign.t; [@key "assignedTo"]
    priority : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type current = {
    status : string;
    ignore_behavior : Derived.Foreign.t; [@key "ignoreBehavior"]
    assigned_to : string; [@key "assignedTo"]
    priority : string;
  }
  [@@deriving to_json]

  type feedback = {
    status : string;
    text : string;
    error : unit;
  }
  [@@deriving to_json]

  type release_fields = {
    id : string option; [@option] [@drop_default]
    version : string;
    date_created : string; [@key "dateCreated"]
    date_released : string option; [@key "dateReleased"]
    first_event : string option; [@key "firstEvent"]
    last_event : string option; [@key "lastEvent"]
    new_issues : int; [@key "newIssues"]
    projects : string list;
    short_version : string option; [@key "shortVersion"] [@option] [@drop_default]
    url : string option; [@option] [@drop_default]
    last_commit : Derived.Foreign.t;
    [@key "lastCommit"]
    last_deploy : Derived.Foreign.t option; [@key "lastDeploy"] [@option] [@drop_default]
  }
  [@@deriving to_json]

  module Read = struct
    open Derived.Lenient
    type fields = { fields : string list option [@option] } [@@deriving of_json]
  end

  type releases = {
    releases : release_fields list;
    has_more : bool; [@key "hasMore"]
  }
  [@@deriving to_json]

  type release = {
    release : release_fields;
    health : unit;
    deploys : Derived.Foreign.t;
    commits : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type release_commit = {
    id : string;
    message : string;
    author : string;
    repository : unit;
    date_created : string; [@key "dateCreated"]
  }
  [@@deriving to_json]

  type timeseries = {
    y_axis : string; [@key "yAxis"]
    interval : string;
    total : int;
    total_includes_incomplete_buckets : bool; [@key "totalIncludesIncompleteBuckets"]
    peak : Derived.Foreign.t;
    ingestion : unit;
    bucket_count : int; [@key "bucketCount"]
    buckets : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type peak = {
    time : string;
    value : int;
  }
  [@@deriving to_json]

  type bucket = {
    time : string;
    value : int;
    incomplete : bool;
    outside_retention : bool; [@key "outsideRetention"]
  }
  [@@deriving to_json]

  type span_links = {
    issue_url : Derived.Foreign.t; [@key "issueUrl"]
  }
  [@@deriving to_json]

  type error_links = {
    issue_url : string; [@key "issueUrl"]
  }
  [@@deriving to_json]

  type search_range = {
    stats_period : string; [@key "statsPeriod"]
    start : unit;
    end_ : unit; [@key "end"]
  }
  [@@deriving to_json]

  type event_user = {
    id : string;
    email : string;
    username : unit;
    name : string;
    ip_address : string; [@key "ipAddress"]
    geo : geo;
  }
  [@@deriving to_json]

  type identity = {
    user : viewer;
    session_constraints : unit; [@key "sessionConstraints"]
  }
  [@@deriving to_json]

  type issue_search = {
    query : string;
    explanation : unit;
    executed_search : issue_query; [@key "executedSearch"]
    url : string;
    presentation_hint : string; [@key "presentationHint"]
    notes : Derived.Foreign.t;
    issues : Derived.Foreign.t;
    suggested_actions : Derived.Foreign.t; [@key "suggestedActions"]
  }
  [@@deriving to_json]

  type event = {
    id : string;
    type_ : string; [@key "type"]
    occurred_at : string; [@key "occurredAt"]
    platform : string;
    message : unit;
    exceptions : Derived.Foreign.t;
    threads : unit;
    thread_count : int; [@key "threadCount"]
    crashed_thread : unit; [@key "crashedThread"]
    request : http_request;
    csp : unit;
    performance : unit;
    metric_alert : unit; [@key "metricAlert"]
    evidence : unit;
    user : Derived.Foreign.t;
    tags : Derived.Foreign.t;
    extra : unit;
    contexts : unit;
  }
  [@@deriving to_json]

  type event_query = {
    issue_id : string; [@key "issueId"]
    query : string;
    time_range : event_range; [@key "timeRange"]
  }
  [@@deriving to_json]

  type tag_result = {
    tag : tag_details;
  }
  [@@deriving to_json]

  type posted_note = {
    organization_slug : string; [@key "organizationSlug"]
    issue_id : string; [@key "issueId"]
    issue_url : string; [@key "issueUrl"]
    note : note;
  }
  [@@deriving to_json]

  type span_row = {
    values : Derived.Foreign.t Derived.Keyed.t;
    links : span_links;
  }
  [@@deriving to_json]

  type error_row = {
    values : Derived.Foreign.t Derived.Keyed.t;
    links : error_links;
  }
  [@@deriving to_json]

  type search_query = {
    dataset : string;
    query : string;
    fields : Derived.Foreign.t;
    sort : string option;
    time_range : search_range; [@key "timeRange"]
  }
  [@@deriving to_json]

  type exception_detail = {
    type_ : string; [@key "type"]
    value : string;
    module_ : unit; [@key "module"]
    mechanism : mechanism;
    stacktrace : stacktrace;
  }
  [@@deriving to_json]

  type issue_events = {
    query : string;
    explanation : unit;
    executed_search : event_query; [@key "executedSearch"]
    url : string;
    issue_url : string; [@key "issueUrl"]
    presentation_hint : string; [@key "presentationHint"]
    notes : Derived.Foreign.t;
    events : Derived.Foreign.t;
    suggested_actions : Derived.Foreign.t; [@key "suggestedActions"]
  }
  [@@deriving to_json]

  type updated_issue = {
    organization_slug : string; [@key "organizationSlug"]
    issue_id : string; [@key "issueId"]
    title : string;
    issue_url : string; [@key "issueUrl"]
    updated : bool;
    changes : changes;
    current : current;
    effect_ : unit; [@key "effect"]
    reason_comment : Derived.Foreign.t; [@key "reasonComment"]
  }
  [@@deriving to_json]

  type events = {
    query : string;
    explanation : unit;
    executed_search : search_query; [@key "executedSearch"]
    url : string;
    presentation_hint : string; [@key "presentationHint"]
    notes : Derived.Foreign.t;
    result_type : string; [@key "resultType"]
    results : Derived.Foreign.t;
    time_series : Derived.Foreign.t; [@key "timeSeries"]
    suggested_actions : Derived.Foreign.t; [@key "suggestedActions"]
  }
  [@@deriving to_json]

  type issue_details = {
    issue : issue;
    related_issues : related; [@key "relatedIssues"]
    event : event;
    seer : Derived.Foreign.t;
    code_location : Derived.Foreign.t; [@key "codeLocation"]
    suspect_commit : Derived.Foreign.t; [@key "suspectCommit"]
    replays : unit;
    external_issues : Derived.Foreign.t; [@key "externalIssues"]
    ai_conversations : unit; [@key "aiConversations"]
    suggested_actions : Derived.Foreign.t; [@key "suggestedActions"]
  }
  [@@deriving to_json]
end

(** Sentry's hosted MCP server (mcp.sentry.dev) over a demo world: its tool names, input schemas and structured answers. *)

(** Where an issue stands now. *)
type standing =
  | Open
  | Fixed of string option  (** Resolved, in the release named if any. *)
  | Muted of string  (** Ignored, with how it comes back. *)

(** One line of an issue's activity. *)
type entry = { id : string; kind : string; author : string; time : string; text : string option }

(** An issue's triage as the person changes it. *)
type triage = { standing : standing; assignee : string option; priority : World.Sentry.priority; activity : entry list  (** Newest first. *) }

let seconds iso =
  Scanf.sscanf iso "%4d-%2d-%2dT%2d:%2d:%2dZ" (fun year month day hour minute second ->
      let year = if month <= 2 then year - 1 else year in
      let era = (if year >= 0 then year else year - 399) / 400 in
      let within = year - (era * 400) in
      let yearly = ((153 * ((month + 9) mod 12)) + 2) / 5 + day - 1 in
      let days = (era * 146097) + (within * 365) + (within / 4) - (within / 100) + yearly - 719468 in
      (days * 86400) + (hour * 3600) + (minute * 60) + second)

let iso moment =
  let t = Unix.gmtime (float_of_int moment) in
  Printf.sprintf "%04d-%02d-%02dT%02d:%02d:%02dZ" (t.tm_year + 1900) (t.tm_mon + 1) t.tm_mday t.tm_hour t.tm_min t.tm_sec

let nullable f = Option.fold ~none:`Null ~some:f
let text value = `String value

let tools (world : World.Sentry.t) =
  let open World.Sentry in
  let web = "https://" ^ world.organization ^ ".sentry.io" in
  let issue_url (issue : issue) = web ^ "/issues/" ^ issue.id ^ "/" in
  let level_name = function Fatal -> "fatal" | Error -> "error" | Warning -> "warning" in
  let priority_name = function High -> "high" | Medium -> "medium" | Low -> "low" in
  let lower = String.lowercase_ascii in
  let contains whole part =
    let whole = lower whole and part = lower part and n = String.length part in
    let rec at i = i + n <= String.length whole && (String.sub whole i n = part || at (i + 1)) in
    n = 0 || at 0
  in
  let people = world.you :: world.members in
  let triages =
    Hashtbl.of_seq
      (List.to_seq
         (List.map
            (fun (issue : issue) ->
              let numbered = List.mapi (fun i (entry : entry) -> { entry with id = Printf.sprintf "%s-%d" issue.id i }) in
              let line kind author time text : entry = { id = ""; kind; author; time; text } in
              ( issue.id,
                {
                  standing = (match issue.status with Unresolved -> Open | Resolved -> Fixed None | Ignored -> Muted "untilEscalating");
                  assignee = issue.assignee;
                  priority = issue.priority;
                  activity =
                    List.rev
                      (numbered
                         ([ line "first_seen" "Sentry" issue.first_seen None ]
                         @ Option.fold ~none:[]
                             ~some:(fun name -> [ line "assigned" name (iso (seconds issue.first_seen + 600)) (Some name) ])
                             issue.assignee
                         @ List.map (fun (note : note) -> line "note" note.author note.time (Some note.text)) issue.notes
                         @
                         match issue.status with
                         | Ignored -> [ line "set_ignored" "Sentry" issue.last_seen (Some "untilEscalating") ]
                         | Unresolved | Resolved -> []));
                } ))
            world.issues))
  in
  let triage (issue : issue) = Hashtbl.find triages issue.id in
  let now () = iso (int_of_float (Unix.time ())) in
  let record (issue : issue) kind text : entry =
    let current = triage issue in
    let entry = { id = Printf.sprintf "%s-%d" issue.id (List.length current.activity); kind; author = world.you.name; time = now (); text } in
    Hashtbl.replace triages issue.id { current with activity = entry :: current.activity };
    entry
  in
  let status_name = function Open -> "unresolved" | Fixed _ -> "resolved" | Muted _ -> "ignored" in
  let substatus (issue : issue) = function
    | Open -> `String (if seconds issue.last_seen - seconds issue.first_seen < 86400 then "new" else "ongoing")
    | Fixed _ -> `Null
    | Muted "untilEscalating" -> `String "archived_until_escalating"
    | Muted "forever" -> `String "archived_forever"
    | Muted _ -> `String "archived_until_condition_met"
  in
  let email name = Option.map (fun (member : member) -> member.email) (List.find_opt (fun (member : member) -> member.name = name) people) in
  let in_app (frame : frame) = not (String.starts_with ~prefix:"node_modules/" frame.file) in
  let crashing (issue : issue) = List.find_opt in_app (List.rev issue.frames) in
  let latest = List.find_map (fun release -> Some release.version) world.releases in
  let failure code id message = Stdlib.Error { Tool.code; id; text = message } in
  let organization arguments k =
    match By_fields.text arguments "organizationSlug" with
    | Some slug when slug <> world.organization -> failure "unknown_organization" (Tool.Named slug) ("No organization " ^ slug)
    | _ -> k ()
  in
  let required_organization arguments k =
    Result.bind (By_fields.given arguments "organizationSlug") (fun _ -> organization arguments k)
  in
  let found arguments k =
    organization arguments (fun () ->
        let wanted =
          match (By_fields.text arguments "issueId", By_fields.text arguments "issueUrl") with
          | Some id, _ -> Some id
          | None, Some url -> List.find_opt (fun part -> part <> "") (List.rev (String.split_on_char '/' url))
          | None, None -> None
        in
        Option.fold
          ~none:(failure "missing_argument" (Tool.Named "issueId") "Missing argument issueId or issueUrl")
          ~some:(fun id -> Option.fold ~none:(Stdlib.Error (Tool.unknown "issue" (`Named id))) ~some:k (List.find_opt (fun (issue : issue) -> issue.id = id) world.issues))
          wanted)
  in
  let sample (issue : issue) i =
    let span = seconds issue.last_seen - seconds issue.first_seen in
    let moment = seconds issue.last_seen - (i * span / max 1 (issue.events - 1)) in
    let name, mail, city = List.nth world.reporters (i mod List.length world.reporters) in
    let tags =
      ("level", level_name issue.level)
      :: List.filter_map
           (fun (key, values) ->
             let total = List.fold_left (fun sum (_, count) -> sum + count) 0 values in
             let rec pick position = function
               | [ (value, _) ] -> Some value
               | (value, count) :: rest -> if position < count then Some value else pick (position - count) rest
               | [] -> None
             in
             Option.map (fun value -> (key, value)) (pick (if total = 0 then 0 else i * 7919 mod total) values))
           issue.tags
    in
    let id = Digest.to_hex (Digest.string (issue.id ^ "/" ^ string_of_int i)) in
    (id, moment, (name, mail, city, i mod List.length world.reporters), tags)
  in
  let user_json (name, mail, city, n) =
    (Wire.event_user_to_json {
        id = (string_of_int (5000 + n));
        email = mail;
        username = ();
        name = name;
        ip_address = (Printf.sprintf "203.0.113.%d" (10 + n));
        geo = {
          country_code = ();
          city = city;
          region = ();
        };
      } :> Yojson.Safe.t)
  in
  let tags_json tags = `List (List.map (fun (key, value) -> (Wire.tag_to_json {
      key = key;
      value = value;
    } :> Yojson.Safe.t)) tags) in
  let location issue = Option.map (fun (frame : frame) -> Printf.sprintf "%s:%d" frame.file frame.line) (crashing issue) in
  let summary (issue : issue) =
    let now = triage issue in
    (Wire.issue_summary_to_json {
        short_id = issue.id;
        title = issue.title;
        url = (issue_url issue);
        status = (status_name now.standing);
        substatus = Derived.Foreign.taken (substatus issue now.standing);
        issue_category = "error";
        occurrences = issue.events;
        users_impacted = issue.users;
        assigned_to = now.assignee;
        assignee_email = (Option.bind now.assignee email);
        reporter = ();
        first_seen = issue.first_seen;
        last_seen = issue.last_seen;
        culprit = issue.culprit;
        seer_actionability = (if Option.is_some issue.cause then "high" else "low");
        project_slug = world.project;
      } :> Yojson.Safe.t)
  in
  let words query = List.filter (fun word -> word <> "") (String.split_on_char ' ' query) in
  let has_tag (issue : issue) key value =
    List.exists (fun (k, values) -> k = key && List.exists (fun (v, _) -> lower v = lower value) values) issue.tags
  in
  let filtered ~noise query =
    List.filter (fun (issue : issue) ->
        let now = triage issue in
        List.for_all
          (fun word ->
            match String.index_opt word ':' with
            | None -> List.mem (lower word) noise || contains issue.title word || contains issue.culprit word || contains issue.id word
            | Some at -> (
                let key = String.sub word 0 at and value = String.sub word (at + 1) (String.length word - at - 1) in
                match (key, lower value) with
                | "is", "unresolved" -> now.standing = Open
                | "is", "resolved" -> ( match now.standing with Fixed _ -> true | Open | Muted _ -> false)
                | "is", ("ignored" | "archived") -> ( match now.standing with Muted _ -> true | Open | Fixed _ -> false)
                | "is", "assigned" -> Option.is_some now.assignee
                | "is", "unassigned" -> Option.is_none now.assignee
                | "level", wanted -> level_name issue.level = wanted
                | ("issue.priority" | "priority"), wanted -> priority_name now.priority = wanted
                | "release", "latest" -> Option.fold ~none:false ~some:(has_tag issue "release") latest
                | "release", wanted -> issue.release = wanted || has_tag issue "release" wanted
                | "environment", wanted -> has_tag issue "environment" wanted
                | "assigned", "me" -> now.assignee = Some world.you.name
                | "assigned", wanted -> Option.fold ~none:false ~some:(fun name -> lower name = wanted || "#" ^ lower name = wanted) now.assignee
                | "issue", wanted -> lower issue.id = wanted
                | _ -> true))
          (words query))
  in
  let ignored arguments =
    let counted mode key = Result.map (fun n -> Printf.sprintf "%s:%d" mode n) (By_fields.given_number arguments key) in
    match Option.value ~default:"untilEscalating" (By_fields.text arguments "ignoreMode") with
    | ("untilEscalating" | "forever") as mode -> Ok mode
    | "forDuration" -> counted "forDuration" "ignoreDurationMinutes"
    | "untilOccurrenceCount" -> counted "untilOccurrenceCount" "ignoreCount"
    | "untilUserCount" -> counted "untilUserCount" "ignoreUserCount"
    | other -> failure "invalid_ignore_mode" (Tool.Named other) ("No ignore mode " ^ other)
  in
  let commit_json (commit : commit) =
    (Wire.suspect_to_json {
        id = commit.sha;
        message = commit.message;
        author = commit.author;
        date_created = commit.date;
      } :> Yojson.Safe.t)
  in
  let deploy_json (release : release) i (deploy : deploy) =
    (Wire.release_summary_to_json {
        id = (Printf.sprintf "%d" (900 + (100 * List.length world.releases) - i));
        environment = deploy.environment;
        date_started = deploy.started;
        date_finished = deploy.finished;
        name = (release.version ^ " to " ^ deploy.environment);
        url = ();
      } :> Yojson.Safe.t)
  in
  let release_fields (release : release) : Wire.release_fields =
    let touched = List.filter (fun (issue : issue) -> issue.release = release.version || has_tag issue "release" release.version) world.issues in
    let earliest pick better = List.fold_left (fun best (issue : issue) -> match best with Some b when better b (pick issue) -> best | _ -> Some (pick issue)) None touched in
    {
      id = None;
      version = release.version;
      date_created = release.created;
      date_released = release.released;
      first_event = earliest (fun issue -> issue.first_seen) (fun best seen -> best <= seen);
      last_event = earliest (fun issue -> issue.last_seen) (fun best seen -> best >= seen);
      new_issues = List.length (List.filter (fun (issue : issue) -> issue.release = release.version) world.issues);
      projects = [ world.project ];
      short_version = None;
      url = None;
      last_commit = Derived.Foreign.taken (nullable commit_json (List.nth_opt release.commits 0));
      last_deploy = None;
    }
  in
  let entry_json (entry : entry) =
    (Wire.activity_entry_to_json {
        id = entry.id;
        type_ = entry.kind;
        author = entry.author;
        date_created = entry.time;
        comment_id = Derived.Foreign.taken (if entry.kind = "note" then `String entry.id else `Null);
        text = Derived.Foreign.taken (nullable text entry.text);
      } :> Yojson.Safe.t)
  in
  let story_end = List.fold_left (fun latest (issue : issue) -> max latest (seconds issue.last_seen)) 0 world.issues in
  let limit arguments default = max 1 (min 100 (By_fields.number arguments "limit" ~default)) in
  [
    {
      By_fields.name = "whoami";
      about = "Identify the authenticated Sentry user: name and email.";
      access = Tool.Reads;
      fields = [ By_fields.optional "fresh" `Boolean "Bypass cached reads." ];
      run =
        (fun _ ->
          Ok
            (Wire.identity_to_json {
                user = {
                  id = world.you.id;
                  name = world.you.name;
                  email = world.you.email;
                };
                session_constraints = ();
              } :> Yojson.Safe.t));
    };
    {
      name = "find_organizations";
      about = "List or search the Sentry organizations the user can access, with each one's slug and region URL.";
      access = Tool.Reads;
      fields = [ By_fields.optional "query" `String "Part of the slug."; By_fields.optional "cursor" `String "The next page." ];
      run =
        (fun arguments ->
          Ok
            (Wire.organizations_to_json {
                organizations = Derived.Foreign.taken (`List
                     (if contains world.organization (Option.value ~default:"" (By_fields.text arguments "query")) then
                        [ (Wire.site_to_json {
                            slug = world.organization;
                            web_url = web;
                            region_url = world.region;
                          } :> Yojson.Safe.t) ]
                      else []));
                has_more = false;
                next_cursor = ();
              } :> Yojson.Safe.t));
    };
    {
      name = "find_projects";
      about = "List or search projects in a Sentry organization.";
      access = Tool.Reads;
      fields =
        [
          By_fields.required "organizationSlug" `String "The organization slug, from find_organizations.";
          By_fields.optional "regionUrl" `String "The organization's region URL.";
          By_fields.optional "query" `String "Part of the slug.";
        ];
      run =
        (fun arguments ->
          required_organization arguments (fun () ->
              Ok
                (Wire.projects_to_json {
                    projects = Derived.Foreign.taken (`List
                         (if contains world.project (Option.value ~default:"" (By_fields.text arguments "query")) then [ (Wire.project_to_json {
                             slug = world.project;
                           } :> Yojson.Safe.t) ]
                          else []));
                    has_more = false;
                    next_cursor = ();
                  } :> Yojson.Safe.t)));
    };
    {
      name = "find_teams";
      about = "List or search teams in a Sentry organization, with each team's slug and numeric id.";
      access = Tool.Reads;
      fields =
        [
          By_fields.required "organizationSlug" `String "The organization slug.";
          By_fields.optional "regionUrl" `String "The organization's region URL.";
          By_fields.optional "query" `String "Part of the slug.";
        ];
      run =
        (fun arguments ->
          required_organization arguments (fun () ->
              let query = Option.value ~default:"" (By_fields.text arguments "query") in
              Ok
                (Wire.teams_to_json {
                    teams = Derived.Foreign.taken (`List
                         (List.filter_map
                            (fun (slug, id) -> if contains slug query then Some (Wire.team_to_json {
                                slug = slug;
                                id = id;
                              } :> Yojson.Safe.t) else None)
                            world.teams));
                    has_more = false;
                    next_cursor = ();
                  } :> Yojson.Safe.t)));
    };
    {
      name = "search_issues";
      about =
        "Search Sentry issues and list them with status, occurrences, users impacted, assignee, and first and last seen. Accepts Sentry issue \
         search syntax, e.g. is:unresolved level:error release:latest assigned:me.";
      access = Tool.Reads;
      fields =
        [
          By_fields.required "organizationSlug" `String "The organization slug, from find_organizations.";
          By_fields.optional "query" `String "Sentry issue search syntax; is:unresolved by default.";
          By_fields.optional "sort" (`Choice [ "date"; "freq"; "new"; "user"; "recommended" ]) "date: last seen; freq: events; new: first seen; user: users.";
          By_fields.optional "projectSlugOrId" `String "The project slug or numeric id.";
          By_fields.optional "regionUrl" `String "The organization's region URL.";
          By_fields.optional "limit" `Integer "Maximum issues to return, 10 by default.";
          By_fields.optional "period" (`Choice [ "1h"; "24h"; "7d"; "14d"; "30d"; "90d" ]) "Only issues with activity in this window.";
        ];
      run =
        (fun arguments ->
          required_organization arguments (fun () ->
              let query = Option.value ~default:"is:unresolved" (By_fields.text arguments "query") in
              let sort = Option.value ~default:"date" (By_fields.text arguments "sort") in
              let period = Option.value ~default:"30d" (By_fields.text arguments "period") in
              let order (a : issue) (b : issue) =
                match sort with
                | "freq" -> compare b.events a.events
                | "new" -> compare b.first_seen a.first_seen
                | "user" -> compare b.users a.users
                | "recommended" -> compare ((triage a).priority, b.events) ((triage b).priority, a.events)
                | _ -> compare b.last_seen a.last_seen
              in
              let project = By_fields.text arguments "projectSlugOrId" in
              let issues =
                match project with
                | Some slug when slug <> world.project -> []
                | _ -> List.filteri (fun i _ -> i < limit arguments 10) (List.stable_sort order (filtered ~noise:[] query world.issues))
              in
              Ok
                (Wire.issue_search_to_json {
                    query = query;
                    explanation = ();
                    executed_search = {
                      query = query;
                      sort = sort;
                      period = period;
                      project_slug_or_id = project;
                    };
                    url = (web ^ "/issues/?query=" ^ query);
                    presentation_hint = "";
                    notes = Derived.Foreign.taken (`List []);
                    issues = Derived.Foreign.taken (`List (List.map summary issues));
                    suggested_actions = Derived.Foreign.taken (`List []);
                  } :> Yojson.Safe.t)));
    };
    {
      name = "get_issue_details";
      about = "One Sentry issue by id or URL: title, status, counts, the latest event with its stack trace, Seer's root cause, the suspect commit and linked tickets.";
      access = Tool.Reads;
      fields =
        [
          By_fields.optional "organizationSlug" `String "The organization slug.";
          By_fields.optional "regionUrl" `String "The organization's region URL.";
          By_fields.optional "issueId" `String "The issue short id, e.g. TAXONOMY-4F.";
          By_fields.optional "eventId" `String "A chosen event instead of the latest.";
          By_fields.optional "issueUrl" `String "The issue URL.";
        ];
      run =
        (fun arguments ->
          found arguments (fun issue ->
              let events = List.init (min 100 issue.events) (sample issue) in
              let chosen =
                match By_fields.text arguments "eventId" with
                | None -> Option.to_result ~none:(Tool.unknown "event" (`Named issue.id)) (List.nth_opt events 0)
                | Some wanted -> Option.to_result ~none:(Tool.unknown "event" (`Named wanted)) (List.find_opt (fun (id, _, _, _) -> id = wanted) events)
              in
              Result.map
                (fun (id, moment, user, tags) ->
                  let now = triage issue in
                  let kind, value =
                    match String.index_opt issue.title ':' with
                    | Some at -> (String.sub issue.title 0 at, String.trim (String.sub issue.title (at + 1) (String.length issue.title - at - 1)))
                    | None -> (issue.title, "")
                  in
                  let meth, url = match String.split_on_char ' ' issue.request with [ meth; url ] -> (meth, url) | _ -> ("GET", issue.request) in
                  let lines = List.map text in
                  (Wire.issue_details_to_json {
                      issue = {
                        short_id = issue.id;
                        title = issue.title;
                        culprit = issue.culprit;
                        first_seen = issue.first_seen;
                        last_seen = issue.last_seen;
                        occurrences = issue.events;
                        users_impacted = issue.users;
                        status = (status_name now.standing);
                        substatus = Derived.Foreign.taken (substatus issue now.standing);
                        assigned_to = now.assignee;
                        issue_type = "error";
                        issue_category = "error";
                        seer_actionability = (if Option.is_some issue.cause then "high" else "low");
                        platform = "node";
                        project = world.project;
                        url = (issue_url issue);
                        location = ();
                        query_pattern = ();
                      };
                      related_issues = {
                        issues = Derived.Foreign.taken (`List
                                (List.filter_map
                                   (fun (other : issue) ->
                                     if other.id <> issue.id && other.title = issue.title then
                                       Some
                                         (Wire.related_issue_to_json {
                                             short_id = other.id;
                                             title = other.title;
                                             status = (status_name (triage other).standing);
                                             project = world.project;
                                             relations = Derived.Foreign.taken (`List [ `String "similar_stacktrace" ]);
                                           } :> Yojson.Safe.t)
                                     else None)
                                   world.issues));
                        unavailable_types = Derived.Foreign.taken (`List []);
                      };
                      event = {
                        id = id;
                        type_ = "error";
                        occurred_at = (iso moment);
                        platform = "node";
                        message = ();
                        exceptions = Derived.Foreign.taken (`List
                                [
                                  (Wire.exception_detail_to_json {
                                      type_ = kind;
                                      value = value;
                                      module_ = ();
                                      mechanism = {
                                        type_ = "generic";
                                        handled = false;
                                      };
                                      stacktrace = {
                                        frames = Derived.Foreign.taken (`List
                                                (List.map
                                                   (fun (frame : frame) ->
                                                     (Wire.stack_frame_to_json {
                                                         filename = frame.file;
                                                         function_ = frame.call;
                                                         line_no = frame.line;
                                                         col_no = frame.column;
                                                         in_app = (in_app frame);
                                                         context_line = frame.code;
                                                         pre_context = Derived.Foreign.taken (`List (lines frame.before));
                                                         post_context = Derived.Foreign.taken (`List (lines frame.after));
                                                       } :> Yojson.Safe.t))
                                                   issue.frames));
                                        frames_omitted = ();
                                      };
                                    } :> Yojson.Safe.t);
                                ]);
                        threads = ();
                        thread_count = 0;
                        crashed_thread = ();
                        request = {
                          method_ = meth;
                          url = url;
                        };
                        csp = ();
                        performance = ();
                        metric_alert = ();
                        evidence = ();
                        user = Derived.Foreign.taken (user_json user);
                        tags = Derived.Foreign.taken (tags_json tags);
                        extra = ();
                        contexts = ();
                      };
                      seer = Derived.Foreign.taken (nullable
                          (fun cause -> (Wire.analysis_to_json {
                              status = "COMPLETED";
                              root_cause = cause;
                              solution = ();
                              failure_reason = ();
                            } :> Yojson.Safe.t))
                          issue.cause);
                      code_location = Derived.Foreign.taken (nullable
                          (fun (frame : frame) ->
                            (Wire.code_location_to_json {
                                repository = ();
                                path = frame.file;
                                line = frame.line;
                                url = (issue_url issue);
                              } :> Yojson.Safe.t))
                          (crashing issue));
                      suspect_commit = Derived.Foreign.taken (nullable
                          (fun (commit : commit) ->
                            (Wire.suspect_commit_to_json {
                                id = commit.sha;
                                message = commit.message;
                                author = commit.author;
                                suspect_commit_type = "via commit in release";
                              } :> Yojson.Safe.t))
                          issue.suspect);
                      replays = ();
                      external_issues = Derived.Foreign.taken (`List
                          (Option.to_list
                             (Option.map
                                (fun key ->
                                  (Wire.external_issue_to_json {
                                      service_type = "jira";
                                      display_name = key;
                                      web_url = (world.tracker ^ "/browse/" ^ key);
                                    } :> Yojson.Safe.t))
                                issue.ticket)));
                      ai_conversations = ();
                      suggested_actions = Derived.Foreign.taken (`List []);
                    } :> Yojson.Safe.t))
                chosen));
    };
    {
      name = "search_issue_events";
      about = "Search the individual events of one Sentry issue, newest first, by environment, release, user or time.";
      access = Tool.Reads;
      fields =
        [
          By_fields.optional "organizationSlug" `String "The organization slug.";
          By_fields.optional "issueId" `String "The issue short id.";
          By_fields.optional "issueUrl" `String "The issue URL.";
          By_fields.optional "query" `String "Sentry event search syntax, e.g. environment:production release:taxonomy@1.3.2.";
          By_fields.optional "sort" `String "-timestamp by default.";
          By_fields.optional "period" `String "Relative time window, e.g. 24h.";
          By_fields.optional "projectSlug" `String "The project slug.";
          By_fields.optional "regionUrl" `String "The organization's region URL.";
          By_fields.optional "limit" `Integer "Maximum events to return, 10 by default.";
        ];
      run =
        (fun arguments ->
          found arguments (fun issue ->
              let query = Option.value ~default:"" (By_fields.text arguments "query") in
              let wanted (_, _, (name, mail, _, _), tags) =
                List.for_all
                  (fun word ->
                    match String.index_opt word ':' with
                    | None -> contains issue.title word || contains name word
                    | Some at -> (
                        let key = String.sub word 0 at and value = String.sub word (at + 1) (String.length word - at - 1) in
                        match key with
                        | "user.email" -> lower mail = lower value
                        | _ -> Option.fold ~none:true ~some:(fun found -> lower found = lower value) (List.assoc_opt key tags)))
                  (words query)
              in
              let events = List.filteri (fun i _ -> i < limit arguments 10) (List.filter wanted (List.init (min 500 issue.events) (sample issue))) in
              Ok
                (Wire.issue_events_to_json {
                    query = query;
                    explanation = ();
                    executed_search = {
                      issue_id = issue.id;
                      query = query;
                      time_range = {
                        stats_period = (Option.value ~default:"14d" (By_fields.text arguments "period"));
                        start = ();
                        end_ = ();
                      };
                    };
                    url = (issue_url issue ^ "events/");
                    issue_url = (issue_url issue);
                    presentation_hint = "";
                    notes = Derived.Foreign.taken (`List []);
                    events = Derived.Foreign.taken (`List
                         (List.map
                            (fun (id, moment, user, tags) ->
                              (Wire.event_summary_to_json {
                                  id = id;
                                  url = (issue_url issue ^ "events/" ^ id ^ "/");
                                  event_type = "error";
                                  title = issue.title;
                                  message = ();
                                  culprit = issue.culprit;
                                  location = Derived.Foreign.taken (nullable text (location issue));
                                  platform = "node";
                                  date_created = (iso moment);
                                  user = Derived.Foreign.taken (user_json user);
                                  tags = Derived.Foreign.taken (tags_json tags);
                                } :> Yojson.Safe.t))
                            events));
                    suggested_actions = Derived.Foreign.taken (`List []);
                  } :> Yojson.Safe.t)));
    };
    {
      name = "get_issue_tag_values";
      about = "The tag value distribution of a Sentry issue: counts of each environment, release, browser, URL or other tag value.";
      access = Tool.Reads;
      fields =
        [
          By_fields.optional "organizationSlug" `String "The organization slug.";
          By_fields.optional "regionUrl" `String "The organization's region URL.";
          By_fields.optional "issueId" `String "The issue short id.";
          By_fields.optional "issueUrl" `String "The issue URL.";
          By_fields.required "tagKey" `String "The tag key, e.g. browser, environment, release, url.";
        ];
      run =
        (fun arguments ->
          found arguments (fun issue ->
              Result.bind (By_fields.given arguments "tagKey") (fun key ->
                  Option.fold
                    ~none:(Stdlib.Error (Tool.unknown "tag" (`Named key)))
                    ~some:(fun values ->
                      Ok
                        (Wire.tag_result_to_json {
                            tag = {
                              key = key;
                              name = (String.capitalize_ascii key);
                              total_values = (List.fold_left (fun sum (_, count) -> sum + count) 0 values);
                              top_values = Derived.Foreign.taken (`List
                                       (List.map
                                          (fun (value, count) ->
                                            (Wire.tag_value_to_json {
                                                value = value;
                                                count = count;
                                                first_seen = issue.first_seen;
                                                last_seen = issue.last_seen;
                                              } :> Yojson.Safe.t))
                                          values));
                            };
                          } :> Yojson.Safe.t))
                    (List.assoc_opt key (("level", [ (level_name issue.level, issue.events) ]) :: issue.tags)))));
    };
    {
      name = "get_issue_activity";
      about = "The activity feed and comments of a Sentry issue: who resolved, ignored, assigned or commented on it, and when.";
      access = Tool.Reads;
      fields =
        [
          By_fields.optional "organizationSlug" `String "The organization slug.";
          By_fields.optional "regionUrl" `String "The organization's region URL.";
          By_fields.optional "issueId" `String "The issue short id.";
          By_fields.optional "issueUrl" `String "The issue URL.";
          By_fields.optional "includeComments" `Boolean "Also list the comments apart.";
          By_fields.optional "limit" `Integer "Maximum entries, 25 by default.";
        ];
      run =
        (fun arguments ->
          found arguments (fun issue ->
              let activity = List.filteri (fun i _ -> i < limit arguments 25) (triage issue).activity in
              Ok
                (Wire.activity_to_json {
                    organization_slug = world.organization;
                    issue_id = issue.id;
                    issue_url = (issue_url issue);
                    activity = Derived.Foreign.taken (`List (List.map entry_json activity));
                    comments = Derived.Foreign.taken (By_fields.flag arguments "includeComments"
                         ~set:(`List (List.map entry_json (List.filter (fun entry -> entry.kind = "note") activity)))
                         ~unset:`Null);
                  } :> Yojson.Safe.t)));
    };
    {
      name = "add_issue_note";
      about = "Add a comment to a Sentry issue's activity, visible to the whole team.";
      access = Tool.Changes;
      fields =
        [
          By_fields.optional "organizationSlug" `String "The organization slug.";
          By_fields.optional "regionUrl" `String "The organization's region URL.";
          By_fields.optional "issueId" `String "The issue short id.";
          By_fields.optional "issueUrl" `String "The issue URL.";
          By_fields.required "text" `String "The comment.";
        ];
      run =
        (fun arguments ->
          found arguments (fun issue ->
              Result.map
                (fun said ->
                  let entry = record issue "note" (Some said) in
                  (Wire.posted_note_to_json {
                      organization_slug = world.organization;
                      issue_id = issue.id;
                      issue_url = (issue_url issue);
                      note = {
                        id = entry.id;
                        type_ = "note";
                        author = entry.author;
                        date_created = entry.time;
                        text = said;
                      };
                    } :> Yojson.Safe.t))
                (By_fields.given arguments "text")));
    };
    {
      name = "update_issue";
      about = "Update a Sentry issue: resolve, ignore or reopen it, assign it to a user or team, or change its priority.";
      access = Tool.Changes;
      fields =
        [
          By_fields.optional "organizationSlug" `String "The organization slug.";
          By_fields.optional "regionUrl" `String "The organization's region URL.";
          By_fields.optional "issueId" `String "The issue short id.";
          By_fields.optional "issueUrl" `String "The issue URL.";
          By_fields.optional "status" (`Choice [ "resolved"; "resolvedInNextRelease"; "unresolved"; "ignored" ]) "The new status.";
          By_fields.optional "assignedTo" `String "user:<id>, team:<id> or team:<slug>; null unassigns. whoami returns your user id.";
          By_fields.optional "priority" (`Choice [ "low"; "medium"; "high" ]) "The new priority.";
          By_fields.optional "ignoreMode" (`Choice [ "untilEscalating"; "forever"; "forDuration"; "untilOccurrenceCount"; "untilUserCount" ]) "When an ignored issue comes back.";
          By_fields.optional "ignoreDurationMinutes" `Integer "Minutes to ignore it, with forDuration.";
          By_fields.optional "ignoreCount" `Integer "Occurrences before it comes back, with untilOccurrenceCount.";
          By_fields.optional "ignoreUserCount" `Integer "Affected users before it comes back, with untilUserCount.";
          By_fields.optional "inRelease" `String "The release that fixes it, as find_releases names it; needs status resolved.";
          By_fields.optional "reason" `String "Posted as a comment on the issue's activity.";
        ];
      run =
        (fun arguments ->
          found arguments (fun issue ->
              let before = triage issue in
              let status =
                match (By_fields.text arguments "status", By_fields.text arguments "ignoreMode", By_fields.text arguments "inRelease") with
                | Some "resolved", _, None -> Ok (Some (Fixed None, "set_resolved", None))
                | Some "resolved", _, Some version ->
                    if List.exists (fun release -> release.version = version) world.releases then Ok (Some (Fixed (Some version), "set_resolved_in_release", Some version))
                    else Stdlib.Error (Tool.unknown "release" (`Named version))
                | _, _, Some version -> failure "release_needs_resolved" (Tool.Named version) "inRelease needs status resolved"
                | Some "resolvedInNextRelease", _, None -> Ok (Some (Fixed latest, "set_resolved_in_release", latest))
                | Some "unresolved", _, None -> Ok (Some (Open, "set_unresolved", None))
                | (Some "ignored", _, None | None, Some _, None) -> Result.map (fun mode -> Some (Muted mode, "set_ignored", Some mode)) (ignored arguments)
                | Some other, _, None -> failure "invalid_status" (Tool.Named other) ("No status " ^ other)
                | None, None, None -> Ok None
              in
              let assignee =
                match By_fields.field arguments "assignedTo" with
                | None -> Ok None
                | Some `Null -> Ok (Some None)
                | Some (`String who) -> (
                    match String.split_on_char ':' who with
                    | [ "user"; id ] ->
                        Option.fold ~none:(Stdlib.Error (Tool.unknown "assignee" (`Named who))) ~some:(fun (member : member) -> Ok (Some (Some member.name)))
                          (List.find_opt (fun (member : member) -> member.id = id) people)
                    | [ "team"; id ] ->
                        Option.fold ~none:(Stdlib.Error (Tool.unknown "assignee" (`Named who))) ~some:(fun (slug, _) -> Ok (Some (Some slug)))
                          (List.find_opt (fun (slug, number) -> slug = id || number = id) world.teams)
                    | _ -> Stdlib.Error (Tool.unknown "assignee" (`Named who)))
                | Some other -> Stdlib.Error (Tool.unknown "assignee" (`Named (Yojson.Safe.to_string other)))
              in
              let priority =
                match By_fields.text arguments "priority" with
                | None -> Ok None
                | Some "high" -> Ok (Some High)
                | Some "medium" -> Ok (Some Medium)
                | Some "low" -> Ok (Some Low)
                | Some other -> failure "invalid_priority" (Tool.Named other) ("No priority " ^ other)
              in
              Result.bind status (fun status ->
                  Result.bind assignee (fun assignee ->
                      Result.map
                        (fun priority ->
                          let standing = Option.fold ~none:before.standing ~some:(fun (standing, _, _) -> standing) status in
                          let owner = Option.value ~default:before.assignee assignee in
                          let rank = Option.value ~default:before.priority priority in
                          Hashtbl.replace triages issue.id { before with standing; assignee = owner; priority = rank };
                          Option.iter (fun (_, kind, said) -> ignore (record issue kind said)) status;
                          Option.iter (fun owner -> ignore (record issue (if Option.is_some owner then "assigned" else "unassigned") owner)) assignee;
                          Option.iter (fun rank -> ignore (record issue "set_priority" (Some (priority_name rank)))) priority;
                          let reason = Option.map (fun said -> (said, record issue "note" (Some said))) (By_fields.text arguments "reason") in
                          let behaviour = function Muted mode -> `String mode | Open | Fixed _ -> `Null in
                          let owner_name = Option.value ~default:"unassigned" in
                          let change differs from to_ = if differs then (Wire.difference_to_json {
                              from_ = Derived.Foreign.taken (from);
                              to_ = Derived.Foreign.taken (to_);
                            } :> Yojson.Safe.t) else `Null in
                          (Wire.updated_issue_to_json {
                              organization_slug = world.organization;
                              issue_id = issue.id;
                              title = issue.title;
                              issue_url = (issue_url issue);
                              updated = (Option.is_some status || Option.is_some assignee || Option.is_some priority);
                              changes = {
                                status = Derived.Foreign.taken (change (status_name standing <> status_name before.standing) (`String (status_name before.standing)) (`String (status_name standing)));
                                ignore_behavior = Derived.Foreign.taken (change (behaviour standing <> behaviour before.standing) (behaviour before.standing) (behaviour standing));
                                assigned_to = Derived.Foreign.taken (change (owner <> before.assignee) (`String (owner_name before.assignee)) (`String (owner_name owner)));
                                priority = Derived.Foreign.taken (change (rank <> before.priority) (`String (priority_name before.priority)) (`String (priority_name rank)));
                              };
                              current = {
                                status = (status_name standing);
                                ignore_behavior = Derived.Foreign.taken (behaviour standing);
                                assigned_to = (owner_name owner);
                                priority = (priority_name rank);
                              };
                              effect_ = ();
                              reason_comment = Derived.Foreign.taken (nullable (fun (said, _) -> (Wire.feedback_to_json {
                                    status = "posted";
                                    text = said;
                                    error = ();
                                  } :> Yojson.Safe.t)) reason);
                            } :> Yojson.Safe.t))
                        priority))));
    };
    {
      name = "find_releases";
      about = "List or search releases in a Sentry organization or project, with dates, new issue count, last commit and last deploy.";
      access = Tool.Reads;
      fields =
        [
          By_fields.required "organizationSlug" `String "The organization slug.";
          By_fields.optional "regionUrl" `String "The organization's region URL.";
          By_fields.optional "projectSlug" `String "The project slug.";
          By_fields.optional "query" `String "Part of the version.";
        ];
      run =
        (fun arguments ->
          required_organization arguments (fun () ->
              let query = Option.value ~default:"" (By_fields.text arguments "query") in
              Ok
                (Wire.releases_to_json {
                    releases =
                      List.filter_map
                        (fun (release : release) ->
                          if contains release.version query then
                            let last_deploy = Derived.Foreign.taken (nullable (deploy_json release 0) (List.nth_opt release.deploys 0)) in
                            Some { (release_fields release) with last_deploy = Some last_deploy }
                          else None)
                        world.releases;
                    has_more = false;
                  } :> Yojson.Safe.t)));
    };
    {
      name = "get_release_details";
      about = "One Sentry release by exact version: its projects, deploys and recent commits.";
      access = Tool.Reads;
      fields =
        [
          By_fields.required "organizationSlug" `String "The organization slug.";
          By_fields.optional "regionUrl" `String "The organization's region URL.";
          By_fields.required "releaseVersion" `String "The exact version, as find_releases returns it.";
          By_fields.optional "projectSlugOrId" `String "The project slug or id.";
          By_fields.optional "includeHealth" `Boolean "Also release health.";
          By_fields.optional "includeDeploys" `Boolean "Also the deploys.";
          By_fields.optional "includeCommits" `Boolean "Also the commits.";
          By_fields.optional "limit" `Integer "Maximum deploys and commits.";
        ];
      run =
        (fun arguments ->
          required_organization arguments (fun () ->
              Result.bind (By_fields.given arguments "releaseVersion") (fun version ->
                  Option.fold
                    ~none:(Stdlib.Error (Tool.unknown "release" (`Named version)))
                    ~some:(fun (release : release) ->
                      let short = match String.index_opt version '@' with Some at -> String.sub version (at + 1) (String.length version - at - 1) | None -> version in
                      let wanted key listed = By_fields.flag arguments key ~set:(`List listed) ~unset:`Null in
                      Ok
                        (Wire.release_to_json {
                            release = {
                              (release_fields release) with id = Some (Digest.to_hex (Digest.string version));
                              short_version = Some short; url = Some (web ^ "/releases/" ^ version ^ "/");
                            };
                            health = ();
                            deploys = Derived.Foreign.taken (wanted "includeDeploys" (List.mapi (deploy_json release) release.deploys));
                            commits = Derived.Foreign.taken (wanted "includeCommits"
                                 (List.map
                                    (fun (commit : commit) ->
                                      (Wire.release_commit_to_json {
                                          id = commit.sha;
                                          message = commit.message;
                                          author = commit.author;
                                          repository = ();
                                          date_created = commit.date;
                                        } :> Yojson.Safe.t))
                                    release.commits));
                          } :> Yojson.Safe.t))
                    (List.find_opt (fun (release : release) -> release.version = version) world.releases))));
    };
    {
      name = "search_errors";
      about =
        "Search Sentry error events: individual events, counts grouped by fields such as issue or release with count(), or a trend over time \
         when the query asks for errors per hour.";
      access = Tool.Reads;
      fields =
        [
          By_fields.required "organizationSlug" `String "The organization slug.";
          By_fields.optional "query" `String "Sentry search syntax or plain words, e.g. issue:TAXONOMY-4F errors per hour.";
          By_fields.optional "fields" `Strings "Columns to return; include count() for aggregates.";
          By_fields.optional "sort" `String "Sort field, - for descending, e.g. -count().";
          By_fields.optional "projectSlug" `String "The project slug.";
          By_fields.optional "period" `String "Relative time window, e.g. 24h or 7d.";
          By_fields.optional "regionUrl" `String "The organization's region URL.";
          By_fields.optional "limit" `Integer "Maximum results, 10 by default.";
        ];
      run =
        (fun arguments ->
          required_organization arguments (fun () ->
              let query = Option.value ~default:"" (By_fields.text arguments "query") in
              let period = Option.value ~default:"24h" (By_fields.text arguments "period") in
              let asked =
                match Derived.read Wire.Read.fields_of_json arguments with
                | Ok { fields } -> Option.value ~default:[] fields
                | Error _ -> []
              in
              let noise = [ "errors"; "error"; "events"; "per"; "hour"; "day"; "over"; "time"; "count"; "trend" ] in
              let issues = filtered ~noise query world.issues in
              let aggregate field = String.contains field '(' in
              let trend = List.exists (fun phrase -> contains query phrase) [ "per hour"; "per day"; "over time"; "trend" ] in
              let groups = List.filter (fun field -> not (aggregate field)) asked in
              let value_of (issue : issue) = function
                | "issue" -> `String issue.id
                | "title" -> `String issue.title
                | "level" -> `String (level_name issue.level)
                | "project" -> `String world.project
                | "culprit" -> `String issue.culprit
                | "release" -> `String issue.release
                | "environment" -> Option.fold ~none:`Null ~some:(fun values -> nullable (fun (value, _) -> `String value) (List.nth_opt values 0)) (List.find_map (function "environment", value -> Some value | _ -> None) issue.tags)
                | _ -> `Null
              in
              let result_type, results, series =
                if trend then
                  let step, count =
                    Scanf.sscanf period "%d%c" (fun n unit -> match unit with 'd' when n > 2 -> (86400, n) | 'd' -> (3600, 24 * n) | 'm' -> (60, n) | _ -> (3600, n))
                  in
                  let finish = (story_end / step * step) + step in
                  let buckets =
                    List.init count (fun i ->
                        let start = finish - ((count - i) * step) in
                        let total =
                          List.fold_left
                            (fun sum (issue : issue) ->
                              let first = seconds issue.first_seen and last = seconds issue.last_seen in
                              let overlap = max 0 (min last (start + step) - max first start) in
                              sum +. (float_of_int issue.events *. float_of_int overlap /. float_of_int (max 1 (last - first))))
                            0. issues
                        in
                        (iso start, int_of_float (Float.round total)))
                  in
                  let total = List.fold_left (fun sum (_, value) -> sum + value) 0 buckets in
                  let peak = List.fold_left (fun best (time, value) -> match best with Some (_, top) when top >= value -> best | _ -> Some (time, value)) None buckets in
                  ( "timeSeries",
                    [],
                    (Wire.timeseries_to_json {
                        y_axis = "count()";
                        interval = (match step with 86400 -> "1d" | 60 -> "1m" | _ -> "1h");
                        total = total;
                        total_includes_incomplete_buckets = false;
                        peak = Derived.Foreign.taken (nullable (fun (time, value) -> (Wire.peak_to_json {
                            time = time;
                            value = value;
                          } :> Yojson.Safe.t)) peak);
                        ingestion = ();
                        bucket_count = count;
                        buckets = Derived.Foreign.taken (`List
                            (List.map
                               (fun (time, value) -> (Wire.bucket_to_json {
                                   time = time;
                                   value = value;
                                   incomplete = false;
                                   outside_retention = false;
                                 } :> Yojson.Safe.t))
                               buckets));
                      } :> Yojson.Safe.t) )
                else if List.exists aggregate asked && groups <> [] then
                  let rows =
                    List.fold_left
                      (fun rows (issue : issue) ->
                        let key = List.map (value_of issue) groups in
                        let events, users, link = Option.value ~default:(0, 0, None) (List.assoc_opt key rows) in
                        (key, (events + issue.events, users + issue.users, if List.mem "issue" groups then Some (issue_url issue) else link)) :: List.remove_assoc key rows)
                      [] issues
                  in
                  let order =
                    match By_fields.text arguments "sort" with
                    | Some sort when not (String.starts_with ~prefix:"-" sort) -> fun (_, (a, _, _)) (_, (b, _, _)) -> compare a b
                    | _ -> fun (_, (a, _, _)) (_, (b, _, _)) -> compare b a
                  in
                  let sorted = List.stable_sort order rows in
                  ( "aggregates",
                    List.filteri (fun i _ -> i < limit arguments 10) sorted
                    |> List.map (fun (key, (events, users, link)) ->
                           (Wire.span_row_to_json {
                               values =
                                 (let columns = List.combine groups key
                                   @ List.filter_map (function "count()" as field -> Some (field, `Int events)
                                       | "count_unique(user)" as field -> Some (field, `Int users) | _ -> None) asked
                                 in
                                 Derived.Keyed.Keyed (List.map (fun (key, value) -> (key, Derived.Foreign.taken value)) columns));
                               links = {
                                 issue_url = Derived.Foreign.taken (nullable text link);
                               };
                             } :> Yojson.Safe.t)),
                    `Null )
                else
                  let columns = if asked = [] then [ "issue"; "title"; "project"; "timestamp"; "level"; "message"; "culprit"; "user.email" ] else asked in
                  let latest =
                    List.stable_sort (fun (_, (_, a, _, _)) (_, (_, b, _, _)) -> compare b a) (List.map (fun (issue : issue) -> (issue, sample issue 0)) issues)
                  in
                  ( "samples",
                    List.filteri (fun i _ -> i < limit arguments 10) latest
                    |> List.map (fun ((issue : issue), (_, moment, (_, mail, _, _), _)) ->
                           (Wire.error_row_to_json {
                               values =
                                 Derived.Keyed.Keyed (List.map
                                   (fun field ->
                                     let value =
                                       match field with
                                       | "timestamp" -> `String (iso moment)
                                       | "message" -> `String issue.title
                                       | "user.email" -> `String mail
                                       | other -> value_of issue other
                                     in
                                     (field, Derived.Foreign.taken value))
                                   columns);
                               links = {
                                 issue_url = (issue_url issue);
                               };
                             } :> Yojson.Safe.t)),
                    `Null )
              in
              Ok
                (Wire.events_to_json {
                    query = query;
                    explanation = ();
                    executed_search = {
                      dataset = "errors";
                      query = query;
                      fields = Derived.Foreign.taken (`List (List.map text asked));
                      sort = (By_fields.text arguments "sort");
                      time_range = {
                        stats_period = period;
                        start = ();
                        end_ = ();
                      };
                    };
                    url = (web ^ "/explore/discover/homepage/?dataset=errors&query=" ^ query);
                    presentation_hint = "";
                    notes = Derived.Foreign.taken (`List []);
                    result_type = result_type;
                    results = Derived.Foreign.taken (`List results);
                    time_series = Derived.Foreign.taken (series);
                    suggested_actions = Derived.Foreign.taken (`List []);
                  } :> Yojson.Safe.t)));
    };
  ]
