open Jsonkit.Primitives

module Wire = struct
  type point = {
    time : string;
    value : float;
  }
  [@@deriving to_json]











  type kube_resource_row = {
    name : string; [@key "Name"]
    namespace : string; [@key "Namespace"]
    status : string; [@key "Status"]
    age : string; [@key "Age"]
    labels : string; [@key "Labels"]
    api_version : string; [@key "apiVersion"]
    kind : string;
  }
  [@@deriving to_json]

  type kube_pod_row = {
    name : string; [@key "Name"]
    ready : string; [@key "Ready"]
    status : string; [@key "Status"]
    restarts : string; [@key "Restarts"]
    age : string; [@key "Age"]
    ip : string; [@key "IP"]
    node : string; [@key "Node"]
    nominated_node : string; [@key "Nominated Node"]
    readiness_gates : string; [@key "Readiness Gates"]
    namespace : string; [@key "Namespace"]
  }
  [@@deriving to_json]

  type kube_deployment_row = {
    name : string; [@key "Name"]
    ready : string; [@key "Ready"]
    up_to_date : int; [@key "Up-to-date"]
    available : int; [@key "Available"]
    age : string; [@key "Age"]
    namespace : string; [@key "Namespace"]
  }
  [@@deriving to_json]

  type app_label = {
    app : string;
  }
  [@@deriving to_json]

  type deployment_strategy = {
    type_ : string; [@key "type"]
  }
  [@@deriving to_json]

  type template_spec = {
    containers : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type container = {
    name : string;
    image : string;
  }
  [@@deriving to_json]

  type deployment_status = {
    replicas : int;
    ready_replicas : int; [@key "readyReplicas"]
    available_replicas : int; [@key "availableReplicas"]
    updated_replicas : int; [@key "updatedReplicas"]
    conditions : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type condition = {
    type_ : string; [@key "type"]
    status : string;
    reason : string;
    message : string;
  }
  [@@deriving to_json]

  type waiting = {
    reason : string;
    message : string;
  }
  [@@deriving to_json]

  type running = {
    started_at : string; [@key "startedAt"]
  }
  [@@deriving to_json]

  type terminated = {
    reason : string;
    exit_code : int; [@key "exitCode"]
    finished_at : string; [@key "finishedAt"]
  }
  [@@deriving to_json]

  type pod_labels = {
    app : string;
    pod_template_hash : string; [@key "pod-template-hash"]
  }
  [@@deriving to_json]

  type owner_reference = {
    api_version : string; [@key "apiVersion"]
    kind : string;
    name : string;
  }
  [@@deriving to_json]

  type pod_spec = {
    node_name : string; [@key "nodeName"]
    containers : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type pod_status = {
    phase : string;
    pod_ip : string; [@key "podIP"]
    start_time : string; [@key "startTime"]
    container_statuses : Derived.Foreign.t; [@key "containerStatuses"]
  }
  [@@deriving to_json]

  type container_status = {
    name : string;
    image : string;
    ready : bool;
    restart_count : int; [@key "restartCount"]
    state : Derived.Foreign.t;
    last_state : Derived.Foreign.t; [@key "lastState"]
  }
  [@@deriving to_json]

  type kube_table = {
    columns : Derived.Foreign.t;
    items : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type kube_namespaced_row = {
    name : string; [@key "Name"]
    status : string; [@key "Status"]
    age : string; [@key "Age"]
    labels : string; [@key "Labels"]
    api_version : string; [@key "apiVersion"]
    kind : string;
  }
  [@@deriving to_json]

  type resource_usage = {
    namespace : string; [@key "Namespace"]
    name : string; [@key "Name"]
    cpu : string; [@key "CPU"]
    memory : string; [@key "Memory"]
  }
  [@@deriving to_json]

  type kube_event = {
    namespace : string; [@key "Namespace"]
    timestamp : string; [@key "Timestamp"]
    type_ : string; [@key "Type"]
    reason : string; [@key "Reason"]
    involved_object : string; [@key "InvolvedObject"]
    message : string; [@key "Message"]
  }
  [@@deriving to_json]

  type kube_namespace = {
    name : string; [@key "Name"]
    status : string; [@key "Status"]
    age : string; [@key "Age"]
  }
  [@@deriving to_json]

  type scaled_meta = {
    name : string;
    namespace : string;
  }
  [@@deriving to_json]

  type scaled_spec = {
    replicas : int;
  }
  [@@deriving to_json]

  type scaled_status = {
    replicas : int;
    selector : string;
  }
  [@@deriving to_json]

  type postgres_count = {
    count : int;
  }
  [@@deriving to_json]

  type postgres_object_name = {
    name : string;
  }
  [@@deriving to_json]

  type postgres_description = {
    schema_name : Derived.Foreign.t;
    object_name : string;
    object_type : string;
    owner : string;
    comment : unit;
    columns : Derived.Foreign.t;
    constraints : Derived.Foreign.t;
    indexes : Derived.Foreign.t;
    triggers : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type postgres_column = {
    column_name : string;
    data_type : string;
    ordinal_position : int;
    is_not_nullable : bool;
    column_default : Derived.Foreign.t;
    column_comment : unit;
  }
  [@@deriving to_json]

  type postgres_constraint = {
    constraint_name : string;
    constraint_type : string;
    constraint_definition : string;
    constraint_columns : Derived.Foreign.t;
    foreign_key_referenced_table : unit;
    foreign_key_referenced_columns : unit;
  }
  [@@deriving to_json]

  type postgres_foreign_key = {
    constraint_name : string;
    constraint_type : string;
    constraint_definition : string;
    constraint_columns : Derived.Foreign.t;
    foreign_key_referenced_table : string;
    foreign_key_referenced_columns : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type postgres_index = {
    index_name : string;
    index_definition : string;
    is_unique : bool;
    is_primary : bool;
    index_method : string;
    index_columns : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type postgres_object = {
    schema_name : Derived.Foreign.t;
    object_name : string;
    object_details : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type postgres_index_stats = {
    schema_name : Derived.Foreign.t;
    table_name : string;
    index_name : string;
    index_type : string;
    is_unique : bool;
    is_primary : bool;
    index_definition : string;
    index_size_bytes : int;
    index_scans : int;
    tuples_read : int;
    tuples_fetched : int;
    is_used : bool;
  }
  [@@deriving to_json]

  type postgres_table_stats = {
    schema_name : Derived.Foreign.t;
    table_name : string;
    owner : string;
    total_size_bytes : int;
    seq_scan : int;
    idx_scan : int;
    idx_scan_ratio_percent : float;
    live_rows : int;
    dead_rows : int;
    dead_row_ratio_percent : float;
    n_tup_ins : int;
    n_tup_upd : int;
    n_tup_del : int;
    last_vacuum : unit;
    last_autovacuum : string;
    last_autoanalyze : string;
  }
  [@@deriving to_json]

  type postgres_connection_stats = {
    pg_version : string;
    is_replica : bool;
    uptime : string;
    max_connections : int;
    current_connections : int;
    active_connections : int;
    pct_connections_used : float;
  }
  [@@deriving to_json]

  type postgres_query_plan = {
    query_plan : Derived.Foreign.t; [@key "QUERY PLAN"]
  }
  [@@deriving to_json]

  type postgres_plan = {
    plan : Derived.Foreign.t; [@key "Plan"]
  }
  [@@deriving to_json]

  type ec2_state = {
    code : int; [@key "Code"]
    name : string; [@key "Name"]
  }
  [@@deriving to_json]

  type ec2_placement = {
    availability_zone : string; [@key "AvailabilityZone"]
  }
  [@@deriving to_json]

  type aws_tag = {
    key : string; [@key "Key"]
    value : string; [@key "Value"]
  }
  [@@deriving to_json]

  type instance_state_name = {
    name : string; [@key "Name"]
  }
  [@@deriving to_json]

  type cloudwatch_alarm = {
    alarm_name : string; [@key "AlarmName"]
    alarm_description : string; [@key "AlarmDescription"]
    state_value : string; [@key "StateValue"]
    state_updated_timestamp : string; [@key "StateUpdatedTimestamp"]
    state_reason : string; [@key "StateReason"]
    namespace : string; [@key "Namespace"]
    metric_name : string; [@key "MetricName"]
    comparison_operator : string; [@key "ComparisonOperator"]
    threshold : float; [@key "Threshold"]
    period : int; [@key "Period"]
    evaluation_periods : int; [@key "EvaluationPeriods"]
  }
  [@@deriving to_json]

  type aws_identity = {
    account : string; [@key "Account"]
    arn : string; [@key "Arn"]
    user_id : string; [@key "UserId"]
  }
  [@@deriving to_json]

  type ec2_reservations = {
    reservations : Derived.Foreign.t; [@key "Reservations"]
  }
  [@@deriving to_json]

  type ec2_reservation = {
    reservation_id : string; [@key "ReservationId"]
    instances : Derived.Foreign.t; [@key "Instances"]
  }
  [@@deriving to_json]

  type cloudwatch_alarms = {
    metric_alarms : Derived.Foreign.t; [@key "MetricAlarms"]
  }
  [@@deriving to_json]

  type cloudwatch_series = {
    label : string; [@key "Label"]
    datapoints : Derived.Foreign.t; [@key "Datapoints"]
  }
  [@@deriving to_json]

  type cloudwatch_point = {
    timestamp : string; [@key "Timestamp"]
    average : float; [@key "Average"]
    unit : string; [@key "Unit"]
  }
  [@@deriving to_json]

  type cloudwatch_metrics = {
    metrics : Derived.Foreign.t; [@key "Metrics"]
  }
  [@@deriving to_json]

  type cloudwatch_metric = {
    namespace : string; [@key "Namespace"]
    metric_name : string; [@key "MetricName"]
    dimensions : Derived.Foreign.t; [@key "Dimensions"]
  }
  [@@deriving to_json]

  type aws_functions = {
    functions : Derived.Foreign.t; [@key "Functions"]
  }
  [@@deriving to_json]

  type aws_function = {
    function_name : string; [@key "FunctionName"]
    function_arn : string; [@key "FunctionArn"]
    runtime : string; [@key "Runtime"]
    memory_size : int; [@key "MemorySize"]
    timeout : int; [@key "Timeout"]
    last_modified : string; [@key "LastModified"]
  }
  [@@deriving to_json]

  type s3_buckets = {
    buckets : Derived.Foreign.t; [@key "Buckets"]
  }
  [@@deriving to_json]

  type s3_bucket = {
    name : string; [@key "Name"]
    creation_date : string; [@key "CreationDate"]
  }
  [@@deriving to_json]

  type aws_regions = {
    regions : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type aws_region = {
    region_id : string;
    region_long_name : string;
  }
  [@@deriving to_json]

  type aws_call = {
    service_name : string;
    operation_name : string;
    region_name : string;
    status : string;
  }
  [@@deriving to_json]

  type aws_result = {
    return_value : Derived.Foreign.t;
    api_calls : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type aws_results = {
    return_value : Derived.Foreign.t;
    api_calls : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type cloudflare_zone = {
    id : string;
    name : string;
    status : string;
    plan : string;
    requests : int;
    threats : int;
    last_purge : string;
  }
  [@@deriving to_json]

  type cloudflare_zones = {
    zones : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type cloudflare_analytics = {
    zone : string;
    requests : Derived.Foreign.t;
    errors : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type cloudflare_workers = {
    workers : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type cloudflare_worker = {
    name : string;
    route : string;
    requests : int;
    errors : int;
    updated : string;
  }
  [@@deriving to_json]

  type cloudflare_purge = {
    zone : Derived.Foreign.t;
    purged : string;
  }
  [@@deriving to_json]

  type actions_run = {
    id : int;
    name : string;
    branch : string;
    pr : Derived.Foreign.t;
    event : string;
    status : string;
    conclusion : Derived.Foreign.t;
    actor : string;
    duration : int;
    started : string;
  }
  [@@deriving to_json]

  type actions_job = {
    id : int;
    name : string;
    status : string;
    conclusion : Derived.Foreign.t;
    duration : int;
    failed_step : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type actions_runs = {
    workflow_runs : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type actions_jobs = {
    jobs : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type actions_log = {
    job_id : int;
    lines : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type docker_image = {
    id : string;
    tags : Derived.Foreign.t;
    short_id : string;
    labels : Derived.Foreign.t;
    repo_tags : Derived.Foreign.t;
    repo_digests : Derived.Foreign.t;
    created : string;
    size : int;
  }
  [@@deriving to_json]

  type docker_port = {
    host_ip : string; [@key "HostIp"]
    host_port : string; [@key "HostPort"]
  }
  [@@deriving to_json]

  type docker_labels = {
    com_docker_compose_service : string; [@key "com.docker.compose.service"]
  }
  [@@deriving to_json]

  type docker_state = {
    status : string; [@key "Status"]
    running : bool; [@key "Running"]
    exit_code : int; [@key "ExitCode"]
    started_at : string; [@key "StartedAt"]
    finished_at : string; [@key "FinishedAt"]
    error : string; [@key "Error"]
  }
  [@@deriving to_json]

  type docker_config = {
    hostname : string;
    user : string;
    image : string;
  }
  [@@deriving to_json]

  type docker_result = {
    result : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type docker_logs = {
    logs : Derived.Foreign.t;
  }
  [@@deriving to_json]



  type docker_container = {
    id : string;
    name : string;
    short_id : string;
    image : docker_image option;
    status : string;
    labels : docker_labels;
    ports : docker_port list Derived.Keyed.t;
    created : string;
    state : docker_state;
    restart_count : int;
    networks : string list;
    mounts : Derived.Foreign.t list;
    config : docker_config;
  }
  [@@deriving to_json]







  type deployment_meta = {
    name : string;
    namespace : string;
    labels : app_label;
    creation_timestamp : string; [@key "creationTimestamp"]
    generation : int;
  }
  [@@deriving to_json]

  type deployment_selector = {
    match_labels : app_label; [@key "matchLabels"]
  }
  [@@deriving to_json]

  type template_meta = {
    labels : app_label;
  }
  [@@deriving to_json]

  type waiting_state = {
    waiting : waiting;
  }
  [@@deriving to_json]

  type running_state = {
    running : running;
  }
  [@@deriving to_json]

  type terminated_state = {
    terminated : terminated;
  }
  [@@deriving to_json]

  type pod_meta = {
    name : string;
    namespace : string;
    labels : pod_labels;
    creation_timestamp : string; [@key "creationTimestamp"]
    owner_references : Derived.Foreign.t; [@key "ownerReferences"]
  }
  [@@deriving to_json]

  type ec2_instance = {
    instance_id : string; [@key "InstanceId"]
    instance_type : string; [@key "InstanceType"]
    state : ec2_state; [@key "State"]
    placement : ec2_placement; [@key "Placement"]
    private_ip_address : string; [@key "PrivateIpAddress"]
    launch_time : string; [@key "LaunchTime"]
    tags : Derived.Foreign.t; [@key "Tags"]
  }
  [@@deriving to_json]

  type instance_state_change = {
    instance_id : string; [@key "InstanceId"]
    previous_state : instance_state_name; [@key "PreviousState"]
    current_state : instance_state_name; [@key "CurrentState"]
  }
  [@@deriving to_json]

  type pod_template = {
    metadata : template_meta;
    spec : template_spec;
  }
  [@@deriving to_json]

  type kube_scaled_deployment = {
    api_version : string; [@key "apiVersion"]
    kind : string;
    metadata : scaled_meta;
    spec : scaled_spec;
    status : scaled_status;
  }
  [@@deriving to_json]

  type kube_pod = {
    api_version : string; [@key "apiVersion"]
    kind : string;
    metadata : pod_meta;
    spec : pod_spec;
    status : pod_status;
  }
  [@@deriving to_json]

  type deployment_spec = {
    replicas : int;
    selector : deployment_selector;
    strategy : deployment_strategy;
    template : pod_template;
  }
  [@@deriving to_json]

  type kube_deployment = {
    api_version : string; [@key "apiVersion"]
    kind : string;
    metadata : deployment_meta;
    spec : deployment_spec;
    status : deployment_status;
  }
  [@@deriving to_json]
end

let keyed fields =
  (Derived.Keyed.to_json Derived.Foreign.to_json (Keyed (List.map (fun (name, value) -> (name, Derived.Foreign.taken value)) fields)) :> Yojson.Safe.t)

let empty () = (Derived.Empty.to_json Derived.Empty.Empty :> Yojson.Safe.t)

let series ~start:(hour, minute) ~step values =
  `List
    (List.mapi
       (fun i value ->
         let at = (hour * 60) + minute + (i * step) in
         (Wire.point_to_json {
             time = (Printf.sprintf "%02d:%02d" (at / 60 mod 24) (at mod 60));
             value = value;
           } :> Yojson.Safe.t))
       values)

let clock () =
  let now = Unix.localtime (Unix.time ()) in
  Printf.sprintf "%02d:%02d" now.tm_hour now.tm_min

let mentions text word =
  let text = String.lowercase_ascii text and word = String.lowercase_ascii word in
  let n = String.length word in
  let rec at i = i + n <= String.length text && (String.sub text i n = word || at (i + 1)) in
  at 0

(** Vercel as its MCP server answers. *)
module Vercel_wire = struct
  (** Vercel's [readyState]. *)
  type state = Queued [@name "QUEUED"] | Building [@name "BUILDING"] | Ready [@name "READY"] | Error [@name "ERROR"] | Canceled [@name "CANCELED"]
  [@@deriving json] [@@compact_variants]

  (** Which environment a deployment or a variable serves. *)
  type target = Production [@name "production"] | Preview [@name "preview"] [@@deriving json, jsonschema] [@@compact_variants]

  (** How Vercel keeps a variable's value. *)
  type secrecy = Sensitive [@name "sensitive"] | Encrypted [@name "encrypted"] | Plain [@name "plain"] [@@deriving json, jsonschema] [@@compact_variants]

  (** What a deployment runs on. *)
  type runtime = Lambdas [@name "LAMBDAS"] [@@deriving to_json] [@@compact_variants]

  (** Where a project's code lives. *)
  type host = Github [@name "github"] [@@deriving to_json] [@@compact_variants]

  (** A person's role in a team. *)
  type role = Team_owner [@name "OWNER"] [@@deriving to_json] [@@compact_variants]

  (** Which stream a build log line came on. *)
  type stream = Command [@name "command"] | Stdout [@name "stdout"] | Stderr [@name "stderr"] [@@deriving to_json] [@@compact_variants]

  type commit_meta = {
    github_commit_ref : string; [@key "githubCommitRef"]
    github_commit_sha : string; [@key "githubCommitSha"]
    github_commit_message : string; [@key "githubCommitMessage"]
    github_commit_author_name : string; [@key "githubCommitAuthorName"]
    github_commit_org : string; [@key "githubCommitOrg"]
    github_commit_repo : string; [@key "githubCommitRepo"]
  }
  [@@deriving to_json]

  type creator = { uid : string; username : string } [@@deriving to_json]

  type repository_link = { type_ : host; [@key "type"] org : string; repo : string; production_branch : string [@key "productionBranch"] }
  [@@deriving to_json]

  type build_log = { created : int; type_ : stream; [@key "type"] text : string } [@@deriving to_json]
  type membership = { role : role } [@@deriving to_json]
  type pagination = { count : int; next : unit; prev : unit } [@@deriving to_json]

  type logs = { deployment_id : string; [@key "deploymentId"] ready_state : state; [@key "readyState"] logs : build_log list } [@@deriving to_json]

  type domain = {
    name : string;
    apex_name : string; [@key "apexName"]
    project_id : string; [@key "projectId"]
    redirect : string option;
    redirect_status_code : int option; [@key "redirectStatusCode"]
    git_branch : string option; [@key "gitBranch"]
    verified : bool;
    created_at : int; [@key "createdAt"]
    updated_at : int; [@key "updatedAt"]
  }
  [@@deriving to_json]

  type environment = {
    id : string;
    key : string;
    kind : secrecy; [@key "type"]
    target : target list;
    configuration_id : unit; [@key "configurationId"]
    created_at : int; [@key "createdAt"]
    updated_at : int; [@key "updatedAt"]
    project_id : string; [@key "projectId"]
    value : string option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type envs = { envs : environment list } [@@deriving to_json]
  type environment_created = { created : environment; failed : unit list } [@@deriving to_json]

  type deployment = {
    id : string option; [@option] [@drop_default]
    uid : string option; [@option] [@drop_default]
    name : string;
    url : string;
    created : int option; [@option] [@drop_default]
    created_at : int; [@key "createdAt"]
    state : state option; [@option] [@drop_default]
    ready_state : state; [@key "readyState"]
    kind : runtime; [@key "type"]
    target : target option;
    project_id : string; [@key "projectId"]
    creator : creator;
    meta : commit_meta;
    inspector_url : string; [@key "inspectorUrl"]
    building_at : int; [@key "buildingAt"]
    ready : int option; [@option] [@drop_default]
    alias : string list option; [@option] [@drop_default]
    alias_assigned : bool option; [@key "aliasAssigned"] [@option] [@drop_default]
    error_code : string option; [@key "errorCode"] [@option] [@drop_default]
    error_message : string option; [@key "errorMessage"] [@option] [@drop_default]
  }
  [@@deriving to_json]

  type project = {
    id : string;
    name : string;
    account_id : string; [@key "accountId"]
    framework : string;
    updated_at : int; [@key "updatedAt"]
    link : repository_link;
    latest_deployments : deployment list; [@key "latestDeployments"]
    targets : deployment Derived.Keyed.t;
  }
  [@@deriving to_json]

  type team = { id : string; slug : string; name : string; membership : membership } [@@deriving to_json]
  type teams = { teams : team list; pagination : pagination } [@@deriving to_json]
  type projects = { projects : project list; pagination : pagination } [@@deriving to_json]
  type deployments = { deployments : deployment list; pagination : pagination } [@@deriving to_json]
  type domains = { domains : domain list; pagination : pagination } [@@deriving to_json]

  (** The environments a variable or a deployment is for, as a list or one name. *)
  module Targets = struct
    type t = Targets of target list

    let of_json json =
      match list_of_json string_of_json json with
      | names -> Targets (List.filter_map (fun name -> match target_of_json (string_to_json name) with target -> Some target | exception Jsonkit.Of_json_error _ -> None) names)
      | exception Jsonkit.Of_json_error _ -> Targets [ target_of_json json ]

    let t_jsonschema = Derived.alternatives [ list_jsonschema target_jsonschema; target_jsonschema ]
  end

  (** The states list_deployments keeps, written as one comma-separated text. *)
  module States = struct
    type t = States of state list

    let of_json json =
      States
        (List.filter_map
           (fun word -> match state_of_json (string_to_json word) with state -> Some state | exception Jsonkit.Of_json_error _ -> None)
           (String.split_on_char ',' (string_of_json json)))

    let t_jsonschema = string_jsonschema
  end

  type limited = { limit : Derived.Number.t option [@option] [@description "Maximum number of teams"] } [@@deriving of_json, jsonschema]

  type projects_wanted = {
    team_id : string option; [@key "teamId"] [@option] [@description "Team ID or slug"]
    search : string option; [@option] [@description "Search projects by the name field"]
    limit : Derived.Number.t option; [@option] [@description "Limit the number of projects returned"]
  }
  [@@deriving of_json, jsonschema]

  type project_wanted = {
    id_or_name : string; [@key "idOrName"] [@description "The unique project identifier or the project name"]
    team_id : string option; [@key "teamId"] [@option] [@description "Team ID or slug"]
  }
  [@@deriving of_json, jsonschema]

  type deployments_wanted = {
    project_id : string option; [@key "projectId"] [@option] [@description "Filter deployments from the given ID or name"]
    target : target option; [@option] [@description "Filter deployments based on the environment"]
    state : States.t option; [@option] [@description "Filter deployments based on their state (BUILDING, ERROR, INITIALIZING, QUEUED, READY, CANCELED)"]
    branch : string option; [@option] [@description "Filter deployments based on the branch name"]
    limit : Derived.Number.t option; [@option] [@description "Maximum number of deployments to list from a request"]
    team_id : string option; [@key "teamId"] [@option] [@description "Team ID or slug"]
  }
  [@@deriving of_json, jsonschema]

  type deployment_wanted = {
    id_or_url : string; [@key "idOrUrl"] [@description "The unique identifier or hostname of the deployment"]
    team_id : string option; [@key "teamId"] [@option] [@description "Team ID or slug"]
  }
  [@@deriving of_json, jsonschema]

  type logs_wanted = {
    id_or_url : string; [@key "idOrUrl"] [@description "The unique identifier or hostname of the deployment"]
    team_id : string; [@key "teamId"] [@description "The team ID or slug"]
    limit : Derived.Number.t option; [@option] [@description "Maximum number of log lines to return"]
    errors_only : Derived.Flag.t option; [@key "errorsOnly"] [@option] [@description "Return only error, stderr, exit, and fatal events"]
  }
  [@@deriving of_json, jsonschema]

  type domains_wanted = {
    id_or_name : string; [@key "idOrName"] [@description "The unique project identifier or the project name"]
    production : Derived.Flag.t option; [@option] [@description "Only production domains when true"]
    team_id : string option; [@key "teamId"] [@option] [@description "Team ID or slug"]
  }
  [@@deriving of_json, jsonschema]

  type envs_wanted = {
    id_or_name : string; [@key "idOrName"] [@description "The unique project identifier or the project name"]
    git_branch : string option; [@key "gitBranch"] [@option] [@description "Git branch of preview variables"]
    team_id : string option; [@key "teamId"] [@option] [@description "Team ID or slug"]
  }
  [@@deriving of_json, jsonschema]

  type new_env = {
    key : string option; [@option] [@description "The variable's name"]
    value : string option; [@option] [@description "Its value"]
    kind : secrecy option; [@key "type"] [@option] [@description "How Vercel keeps it"]
    target : Targets.t option; [@option] [@description "The environments it is for"]
  }
  [@@deriving of_json, jsonschema]

  type env_created = {
    id_or_name : string; [@key "idOrName"] [@description "The unique project identifier or the project name"]
    upsert : Derived.Flag.t option; [@option] [@description "Allow override of environment variable if it already exists"]
    team_id : string option; [@key "teamId"] [@option] [@description "Team ID or slug"]
    request_body : new_env; [@key "requestBody"] [@description "{ key, value, type: plain | encrypted | sensitive, target: [production, preview] }"]
  }
  [@@deriving of_json, jsonschema]

  type git_source = { ref_ : string option [@key "ref"] [@option] [@description "The branch"] } [@@deriving of_json, jsonschema]

  type new_deployment = {
    name : string option; [@option] [@description "The project's name"]
    deployment_id : string option; [@key "deploymentId"] [@option] [@description "The deployment to redeploy"]
    target : Targets.t option; [@option] [@description "production or preview"]
    git_source : git_source option; [@key "gitSource"] [@option] [@description "Where the code comes from"]
  }
  [@@deriving of_json, jsonschema]

  type deployment_created = {
    force_new : string option; [@key "forceNew"] [@option] [@description "Set to 1 to bypass deployment deduplication"]
    team_id : string option; [@key "teamId"] [@option] [@description "Team ID or slug"]
    request_body : new_deployment; [@key "requestBody"] [@description "{ name, deploymentId, target: production | preview, gitSource: { ref } }"]
  }
  [@@deriving of_json, jsonschema]

  type canceled = {
    id : string; [@description "The unique identifier of the deployment"]
    team_id : string option; [@key "teamId"] [@option] [@description "Team ID or slug"]
  }
  [@@deriving of_json, jsonschema]

  type promoted = {
    project_id : string; [@key "projectId"] [@description "The project ID"]
    deployment_id : string; [@key "deploymentId"] [@description "The deployment ID"]
    team_id : string option; [@key "teamId"] [@option] [@description "Team ID or slug"]
  }
  [@@deriving of_json, jsonschema]

  type rolled_back = {
    project_id : string; [@key "projectId"] [@description "The project ID"]
    deployment_id : string; [@key "deploymentId"] [@description "The ID of the deployment to rollback to"]
    description : string option; [@option] [@description "The reason for the rollback"]
    team_id : string option; [@key "teamId"] [@option] [@description "Team ID or slug"]
  }
  [@@deriving of_json, jsonschema]
end

let vercel (world : World.Vercel.t) =
  let open World.Vercel in
  let team = world.team in
  let epoch stamp =
    Scanf.sscanf stamp "%d-%d-%dT%d:%d" (fun year month day hour minute ->
        let year = if month <= 2 then year - 1 else year in
        let era = year / 400 in
        let within = year - (era * 400) in
        let shifted = (month + 9) mod 12 in
        let of_year = ((153 * shifted) + 2) / 5 + day - 1 in
        let of_era = (within * 365) + (within / 4) - (within / 100) + of_year in
        let days = (era * 146097) + of_era - 719468 in
        ((days * 1440) + (hour * 60) + minute) * 60_000)
  in
  let now () = int_of_float (Unix.gettimeofday () *. 1000.) in
  let deployments = ref world.deployments in
  let stamps = Hashtbl.of_seq (List.to_seq (List.map (fun d -> (d.id, epoch d.created)) world.deployments)) in
  let failures = ref world.failures in
  let settling = Hashtbl.create 4 in
  let pointers = Hashtbl.create 2 in
  let envs = Hashtbl.of_seq (List.to_seq (List.map (fun p -> (p.name, p.envs)) world.projects)) in
  let made = ref 0 in
  let stamp d = Option.value ~default:0 (Hashtbl.find_opt stamps d.id) in
  let state d =
    Option.fold ~none:d.state ~some:(fun (at, final) -> if now () < at then Building else final) (Hashtbl.find_opt settling d.id)
  in
  let said : World.Vercel.state -> Vercel_wire.state = function Queued -> Queued | Building -> Building | Ready -> Ready | Error -> Error | Canceled -> Canceled in
  let aimed : World.Vercel.target -> Vercel_wire.target = function Production -> Production | Preview -> Preview in
  let meant : Vercel_wire.target -> World.Vercel.target = function Production -> Production | Preview -> Preview in
  let url d = String.concat "-" [ d.project; String.lowercase_ascii (String.sub d.id 4 (String.length d.id - 4)); team.slug ] ^ ".vercel.app" in
  let username d = String.lowercase_ascii d.author in
  let current p =
    Option.fold
      ~none:
        (List.find_opt (fun d -> d.project = p.name && d.target = Production && state d = Ready)
           (List.sort (fun a b -> compare (stamp b) (stamp a)) !deployments))
      ~some:(fun id -> List.find_opt (fun d -> d.id = id) !deployments)
      (Hashtbl.find_opt pointers p.name)
  in
  let project_of d = List.find_opt (fun p -> p.name = d.project) world.projects in
  let serving d =
    Option.fold ~none:[]
      ~some:(fun p ->
        if Option.map (fun c -> c.id) (current p) = Some d.id then
          List.filter_map (fun domain -> match domain.serves with Production_domain -> Some domain.domain | Branch _ | Redirect _ -> None) p.domains
        else [])
      (project_of d)
  in
  let failure_of d = List.find_opt (fun f -> f.failed = d.id) !failures in
  let summary d : Vercel_wire.deployment =
    let org, repo =
      Option.fold ~none:(team.slug, d.project)
        ~some:(fun p -> match String.split_on_char '/' p.repo with [ org; repo ] -> (org, repo) | _ -> (team.slug, p.repo))
        (project_of d)
    in
    let created = stamp d in
    let ready =
      match state d with
      | Ready | Error | Canceled -> Some (created + 4000 + (d.seconds * 1000))
      | Queued | Building -> None
    in
    {
      id = None;
      uid = Some d.id;
      name = d.project;
      url = url d;
      created = Some created;
      created_at = created;
      state = Some (said (state d));
      ready_state = said (state d);
      kind = Lambdas;
      target = (match d.target with Production -> Some Production | Preview -> None);
      project_id = Option.fold ~none:"" ~some:(fun p -> p.project_id) (project_of d);
      creator = { uid = "usr_" ^ username d; username = username d };
      meta =
        { github_commit_ref = d.branch; github_commit_sha = d.sha; github_commit_message = d.message;
          github_commit_author_name = d.author; github_commit_org = org; github_commit_repo = repo };
      inspector_url = String.concat "/" [ "https://vercel.com"; team.slug; d.project; String.sub d.id 4 (String.length d.id - 4) ];
      building_at = created + 4000;
      ready;
      alias = None;
      alias_assigned = None;
      error_code = None;
      error_message = None;
    }
  in
  let described d : Vercel_wire.deployment =
    let aliases = serving d in
    let error_code, error_message =
      match state d, failure_of d with
      | Error, Some f -> (Some "BUILD_FAILED", Some (List.nth f.log (List.length f.log - 1)))
      | _ -> (None, None)
    in
    { (summary d) with id = Some d.id; uid = None; created = None; state = None;
      alias = Some aliases; alias_assigned = Some (aliases <> []); error_code; error_message }
  in
  let project_json p : Vercel_wire.project =
    let latest = List.filteri (fun i _ -> i < 3) (List.filter (fun d -> d.project = p.name) !deployments) in
    let org, repo = match String.split_on_char '/' p.repo with [ org; repo ] -> (org, repo) | _ -> (team.slug, p.repo) in
    {
      id = p.project_id;
      name = p.name;
      account_id = team.team_id;
      framework = p.framework;
      updated_at = epoch p.updated;
      link = { type_ = Github; org; repo; production_branch = "main" };
      latest_deployments = List.map summary latest;
      targets = Derived.Keyed.Keyed (Option.fold ~none:[] ~some:(fun d -> [ ("production", described d) ]) (current p));
    }
  in
  let pagination count : Vercel_wire.pagination = { count; next = (); prev = () } in
  let teamed team_id =
    Option.fold ~none:(Ok team)
      ~some:(fun given -> if given = team.team_id || given = team.slug then Ok team else Error (Tool.unknown "team" (`Named given)))
      team_id
  in
  let project_named wanted =
    Option.to_result ~none:(Tool.unknown "project" (`Named wanted)) (List.find_opt (fun p -> p.project_id = wanted || p.name = wanted) world.projects)
  in
  let project team_id wanted = Result.bind (teamed team_id) (fun _ -> project_named wanted) in
  let deployment team_id wanted =
    Result.bind (teamed team_id) (fun _ ->
        Option.to_result ~none:(Tool.unknown "deployment" (`Named wanted)) (List.find_opt (fun d -> d.id = wanted || url d = wanted || "https://" ^ url d = wanted) !deployments))
  in
  let env_json p env : Vercel_wire.environment =
    {
      id = "env_" ^ String.concat "" (String.split_on_char '_' (String.lowercase_ascii env.key));
      key = env.key;
      kind = (match env.secrecy with Sensitive -> Sensitive | Encrypted -> Encrypted | Plain -> Plain);
      target = List.map aimed env.targets;
      configuration_id = ();
      created_at = epoch env.updated;
      updated_at = epoch env.updated;
      project_id = p.project_id;
      value = (match env.secrecy with Plain -> Some env.value | Encrypted | Sensitive -> None);
    }
  in
  let targets_of = Option.fold ~none:[] ~some:(fun (Vercel_wire.Targets.Targets targets) -> List.map meant targets) in
  let log_lines d =
    let start : (Vercel_wire.stream * string) list =
      [
        (Command, "Cloning github.com/" ^ Option.fold ~none:d.project ~some:(fun p -> p.repo) (project_of d) ^ " (Branch: " ^ d.branch ^ ", Commit: " ^ d.sha ^ ")");
        (Stdout, "Running \"vercel build\"");
        (Stdout, "Installing dependencies...");
        (Command, "Running \"npm run build\"");
      ]
    in
    let rest : (Vercel_wire.stream * string) list =
      match (state d, failure_of d) with
      | Error, Some f ->
          List.map
            (fun line ->
              ( (if List.exists (fun prefix -> String.starts_with ~prefix line) [ "Error"; "❌"; "Type error"; "Failed"; "    at"; "./"; "src/" ] then Vercel_wire.Stderr else Vercel_wire.Stdout),
                line ))
            f.log
      | Error, None -> [ (Stderr, "Error: Command \"npm run build\" exited with 1") ]
      | Building, _ | Queued, _ -> [ (Stdout, "Creating an optimized production build ...") ]
      | Canceled, _ -> [ (Stdout, "Build canceled by " ^ username d) ]
      | Ready, _ ->
          [
            (Stdout, Printf.sprintf "Compiled successfully in %ds" (max 1 (d.seconds - 12)));
            (Stdout, "Collecting page data ...");
            (Stdout, "Deploying outputs...");
            (Stdout, "Deployment completed");
          ]
    in
    List.mapi (fun i (kind, text) : Vercel_wire.build_log -> { created = stamp d + 4000 + (i * 900); type_ = kind; text }) (start @ rest)
  in
  let redeploy source target =
    incr made;
    let fresh =
      {
        source with
        id = Printf.sprintf "dpl_%dRd%s" !made (String.sub source.id 4 3);
        state = Building;
        target;
        author = "You";
        created = source.created;
        seconds = max 20 source.seconds;
      }
    in
    let ready_in =
      match (List.find_opt (fun f -> f.failed = source.id) !failures, project_of source) with
      | Some { cause = Missing_env key; _ }, Some p
        when List.exists (fun env -> env.key = key && List.mem target env.targets) (Option.value ~default:[] (Hashtbl.find_opt envs p.name)) ->
          Ready
      | Some f, _ ->
          failures := { f with failed = fresh.id } :: !failures;
          Error
      | None, _ -> Ready
    in
    Hashtbl.replace stamps fresh.id (now ());
    Hashtbl.replace settling fresh.id (now () + 6000, ready_in);
    if target = Production then Hashtbl.remove pointers source.project;
    deployments := fresh :: !deployments;
    fresh
  in
  let point team_id project_id deployment_id way =
    Result.bind (project team_id project_id) (fun p ->
        Result.bind (deployment team_id deployment_id) (fun d ->
            match (d.project = p.name, state d, way, d.target) with
            | false, _, _, _ -> Error (Tool.unknown "deployment" (`Named d.id))
            | true, Ready, `Promote, _ | true, Ready, `Rollback, Production ->
                Hashtbl.replace pointers p.name d.id;
                Ok Derived.Empty.Empty
            | true, _, _, _ -> Error { Tool.code = "not_promotable"; id = Tool.Named d.id; text = "Only a ready deployment can serve production" }))
  in
  let required key = Option.to_result ~none:{ Tool.code = "missing_argument"; id = Tool.Named key; text = "Missing argument " ^ key } in
  [
    Tool.typed ~name:"list_teams" ~about:"List the teams you can access." Tool.Reads
      { Derived.schema = Vercel_wire.limited_jsonschema; of_json = Vercel_wire.limited_of_json } Vercel_wire.teams_to_json
      (fun (_ : Vercel_wire.limited) ->
        Ok { Vercel_wire.teams = [ { id = team.team_id; slug = team.slug; name = team.team_name; membership = { role = Team_owner } } ]; pagination = pagination 1 });
    Tool.typed ~name:"list_projects" ~about:"List projects in your account or selected team." Tool.Reads
      { Derived.schema = Vercel_wire.projects_wanted_jsonschema; of_json = Vercel_wire.projects_wanted_of_json } Vercel_wire.projects_to_json
      (fun ({ team_id; search; _ } : Vercel_wire.projects_wanted) ->
        Result.map
          (fun _ ->
            let shown = List.filter (fun p -> Option.fold ~none:true ~some:(fun words -> mentions p.name words) search) world.projects in
            { Vercel_wire.projects = List.map project_json shown; pagination = pagination (List.length shown) })
          (teamed team_id));
    Tool.typed ~name:"get_project" ~about:"Get a project by ID or name, including its configuration." Tool.Reads
      { Derived.schema = Vercel_wire.project_wanted_jsonschema; of_json = Vercel_wire.project_wanted_of_json } Vercel_wire.project_to_json
      (fun ({ id_or_name; team_id } : Vercel_wire.project_wanted) -> Result.map project_json (project team_id id_or_name));
    Tool.typed ~name:"list_deployments" ~about:"List deployments, optionally filtered by project." Tool.Reads
      { Derived.schema = Vercel_wire.deployments_wanted_jsonschema; of_json = Vercel_wire.deployments_wanted_of_json } Vercel_wire.deployments_to_json
      (fun ({ project_id; target; state = states; branch; limit; team_id } : Vercel_wire.deployments_wanted) ->
        Result.bind (teamed team_id) (fun _ ->
            Result.map
              (fun within ->
                let keeps d =
                  Option.fold ~none:true ~some:(fun p -> p.name = d.project) within
                  && Option.fold ~none:true ~some:(fun wanted -> wanted = aimed d.target) target
                  && Option.fold ~none:true ~some:(fun (Vercel_wire.States.States wanted) -> List.mem (said (state d)) wanted) states
                  && Option.fold ~none:true ~some:(fun wanted -> wanted = d.branch) branch
                in
                let shown =
                  List.filteri (fun i _ -> i < Derived.Number.value ~default:20 limit) (List.sort (fun a b -> compare (stamp b) (stamp a)) (List.filter keeps !deployments))
                in
                { Vercel_wire.deployments = List.map summary shown; pagination = pagination (List.length shown) })
              (Option.fold ~none:(Ok None) ~some:(fun wanted -> Result.map Option.some (project_named wanted)) project_id)));
    Tool.typed ~name:"get_deployment" ~about:"Get a deployment by ID or hostname." Tool.Reads
      { Derived.schema = Vercel_wire.deployment_wanted_jsonschema; of_json = Vercel_wire.deployment_wanted_of_json } Vercel_wire.deployment_to_json
      (fun ({ id_or_url; team_id } : Vercel_wire.deployment_wanted) -> Result.map described (deployment team_id id_or_url));
    Tool.typed ~name:"get_deployment_build_logs" ~about:"Get the build logs for a deployment by ID or URL, to investigate why a build failed." Tool.Reads
      { Derived.schema = Vercel_wire.logs_wanted_jsonschema; of_json = Vercel_wire.logs_wanted_of_json } Vercel_wire.logs_to_json
      (fun ({ id_or_url; team_id; limit; errors_only } : Vercel_wire.logs_wanted) ->
        Result.map
          (fun d : Vercel_wire.logs ->
            let lines = Derived.Flag.fold ~on:(List.filter (fun (line : Vercel_wire.build_log) -> line.type_ = Stderr) (log_lines d)) ~off:(log_lines d) errors_only in
            let limit = Derived.Number.value ~default:100 limit in
            { deployment_id = d.id; ready_state = said (state d); logs = List.filteri (fun i _ -> i >= List.length lines - limit) lines })
          (deployment (Some team_id) id_or_url));
    Tool.typed ~name:"list_project_domains" ~about:"Retrieve project domains by project by id or name." Tool.Reads
      { Derived.schema = Vercel_wire.domains_wanted_jsonschema; of_json = Vercel_wire.domains_wanted_of_json } Vercel_wire.domains_to_json
      (fun ({ id_or_name; production; team_id } : Vercel_wire.domains_wanted) ->
        Result.map
          (fun p ->
            let shown = List.filter (fun domain -> Derived.Flag.fold ~on:(domain.serves = Production_domain) ~off:true production) p.domains in
            let created = epoch p.updated - (86_400_000 * 30) in
            {
              Vercel_wire.domains =
                List.map
                  (fun domain : Vercel_wire.domain ->
                    let apex = match List.rev (String.split_on_char '.' domain.domain) with top :: name :: _ -> name ^ "." ^ top | _ -> domain.domain in
                    {
                      name = domain.domain;
                      apex_name = apex;
                      project_id = p.project_id;
                      redirect = (match domain.serves with Redirect target -> Some target | Production_domain | Branch _ -> None);
                      redirect_status_code = (match domain.serves with Redirect _ -> Some 308 | Production_domain | Branch _ -> None);
                      git_branch = (match domain.serves with Branch branch -> Some branch | Production_domain | Redirect _ -> None);
                      verified = true;
                      created_at = created;
                      updated_at = created;
                    })
                  shown;
              pagination = pagination (List.length shown);
            })
          (project team_id id_or_name));
    Tool.typed ~name:"filter_project_envs" ~about:"Retrieve the environment variables of a project by id or name." Tool.Reads
      { Derived.schema = Vercel_wire.envs_wanted_jsonschema; of_json = Vercel_wire.envs_wanted_of_json } Vercel_wire.envs_to_json
      (fun ({ id_or_name; team_id; _ } : Vercel_wire.envs_wanted) ->
        Result.map (fun p -> { Vercel_wire.envs = List.map (env_json p) (Option.value ~default:[] (Hashtbl.find_opt envs p.name)) }) (project team_id id_or_name));
    Tool.typed ~name:"create_project_env" ~about:"Create one or more environment variables." Tool.Changes
      { Derived.schema = Vercel_wire.env_created_jsonschema; of_json = Vercel_wire.env_created_of_json } Vercel_wire.environment_created_to_json
      (fun ({ id_or_name; upsert; team_id; request_body = wanted } : Vercel_wire.env_created) ->
        Result.bind (project team_id id_or_name) (fun p ->
            Result.bind (required "key" wanted.key) (fun key ->
                Result.bind (required "value" wanted.value) (fun value ->
                    match targets_of wanted.target with
                    | [] -> Error { Tool.code = "missing_argument"; id = Tool.Named "target"; text = "Missing argument target" }
                    | targets ->
                        let present = Option.value ~default:[] (Hashtbl.find_opt envs p.name) in
                        let clashes env = env.key = key && List.exists (fun target -> List.mem target env.targets) targets in
                        if List.exists clashes present && Derived.Flag.fold ~on:`Override ~off:`Keep upsert = `Keep then
                          Error { Tool.code = "env_exists"; id = Tool.Named key; text = "The variable already exists in that environment" }
                        else
                          let secrecy = match wanted.kind with Some Sensitive -> Sensitive | Some Plain -> Plain | Some Encrypted | None -> Encrypted in
                          let t = Unix.gmtime (Unix.time ()) in
                          let today = Printf.sprintf "%04d-%02d-%02dT%02d:%02d" (t.tm_year + 1900) (t.tm_mon + 1) t.tm_mday t.tm_hour t.tm_min in
                          let created = { key; value; targets; secrecy; updated = today } in
                          let kept =
                            List.filter_map
                              (fun env ->
                                if env.key <> key then Some env
                                else match List.filter (fun target -> not (List.mem target targets)) env.targets with [] -> None | rest -> Some { env with targets = rest })
                              present
                          in
                          Hashtbl.replace envs p.name (kept @ [ created ]);
                          Ok { Vercel_wire.created = env_json p created; failed = [] }))));
    Tool.typed ~name:"create_deployment" ~about:"Create a deployment from a Git source, or redeploy an existing one with requestBody.deploymentId." Tool.Changes
      { Derived.schema = Vercel_wire.deployment_created_jsonschema; of_json = Vercel_wire.deployment_created_of_json } Vercel_wire.deployment_to_json
      (fun ({ team_id; request_body = wanted; _ } : Vercel_wire.deployment_created) ->
        Result.bind (teamed team_id) (fun _ ->
            let target_or source = match targets_of wanted.target with target :: _ -> target | [] -> source.target in
            match wanted.deployment_id with
            | Some id ->
                Result.map
                  (fun source -> described (redeploy source (target_or source)))
                  (Option.to_result ~none:(Tool.unknown "deployment" (`Named id)) (List.find_opt (fun d -> d.id = id) !deployments))
            | None ->
                Result.bind (required "name" wanted.name) (fun name ->
                    let branch = Option.value ~default:"main" (Option.bind wanted.git_source (fun (source : Vercel_wire.git_source) -> source.ref_)) in
                    Result.map
                      (fun source -> described (redeploy source (target_or source)))
                      (Option.to_result ~none:(Tool.unknown "branch" (`Named branch))
                         (List.find_opt (fun d -> d.project = name && d.branch = branch) (List.sort (fun a b -> compare (stamp b) (stamp a)) !deployments))))));
    Tool.typed ~name:"cancel_deployment" ~about:"Cancel a deployment." Tool.Changes
      { Derived.schema = Vercel_wire.canceled_jsonschema; of_json = Vercel_wire.canceled_of_json } Vercel_wire.deployment_to_json
      (fun ({ id; team_id } : Vercel_wire.canceled) ->
        Result.bind (deployment team_id id) (fun d ->
            match state d with
            | Building | Queued ->
                let canceled = { d with state = Canceled } in
                Hashtbl.remove settling d.id;
                deployments := List.map (fun other -> if other.id = d.id then canceled else other) !deployments;
                Ok (described canceled)
            | Ready | Error | Canceled -> Error { Tool.code = "not_cancelable"; id = Tool.Named d.id; text = "Only a queued or building deployment can be canceled" }));
    Tool.typed ~name:"request_promote" ~about:"Point production traffic to a given deployment." Tool.Changes
      { Derived.schema = Vercel_wire.promoted_jsonschema; of_json = Vercel_wire.promoted_of_json } Derived.Empty.to_json
      (fun ({ project_id; deployment_id; team_id } : Vercel_wire.promoted) -> point team_id project_id deployment_id `Promote);
    Tool.typed ~name:"request_rollback" ~about:"Point production traffic to a previous production deployment by ID." Tool.Changes
      { Derived.schema = Vercel_wire.rolled_back_jsonschema; of_json = Vercel_wire.rolled_back_of_json } Derived.Empty.to_json
      (fun ({ project_id; deployment_id; team_id; _ } : Vercel_wire.rolled_back) -> point team_id project_id deployment_id `Rollback);
  ]


(** A pod the demo cluster runs for a deployment, as it stands now. *)
type pod = {
  deployment : World.Kubernetes.deployment;
  slot : int;  (** Its index among the deployment's replicas. *)
  pod_name : string;
  pod_health : World.Kubernetes.health option;
  restarts : int;
  pod_age : string;
  node : string;
  ip : string;
}

let kubernetes (world : World.Kubernetes.t) =
  let open World.Kubernetes in
  let replicas = Hashtbl.of_seq (List.to_seq (List.map (fun d -> (d.name, d.replicas)) world.deployments)) in
  let suffixes = [| "x7k2p"; "m4q9z"; "b8n3r"; "t2w6d"; "h5j1c"; "f9v4s"; "q3l8m"; "z6y2a" |] in
  let fresh = [| "c4d8f"; "w2r7k"; "j6t1n"; "p9s3v"; "g5x8b"; "y1m4h"; "k7q2z"; "d3w6s" |] in
  let replaced = Hashtbl.create 4 in
  let made = ref 0 in
  let clock = "2026-11-18T09:41:00Z" in
  let minutes age =
    Scanf.sscanf_opt age "%d%s" (fun n unit -> match unit with "s" -> 0 | "m" -> n | "h" -> n * 60 | "d" -> n * 1440 | _ -> 0) |> Option.value ~default:0
  in
  let stamp age =
    let total = (9 * 60) + 41 - minutes age in
    if total >= 0 then Printf.sprintf "2026-11-18T%02d:%02d:00Z" (total / 60) (total mod 60) else Printf.sprintf "2026-11-%02dT08:00:00Z" (max 1 (18 + (total / 1440) - 1))
  in
  let pods d =
    List.init (Option.value ~default:0 (Hashtbl.find_opt replicas d.name)) (fun i ->
        let recreated = Hashtbl.find_opt replaced (d.name, i) in
        let suffix = Option.value ~default:suffixes.(i mod Array.length suffixes) recreated in
        let health = Option.map (fun t -> t.health) (List.find_opt (fun t -> t.owner = d.name && t.index = i) world.troubles) in
        let restarts = match (recreated, health) with Some _, _ -> 0 | None, Some (Crashing { restarts; _ }) -> restarts | None, Some (Restarted n) -> n | None, None -> 0 in
        let node_index = (i + String.length d.name) mod List.length world.nodes in
        {
          deployment = d;
          slot = i;
          pod_name = String.concat "-" [ d.name; d.hash; suffix ];
          pod_health = health;
          restarts;
          pod_age = Option.fold ~none:d.age ~some:(fun _ -> "40s") recreated;
          node = List.nth world.nodes node_index;
          ip = Printf.sprintf "10.0.%d.%d" (node_index + 1) (20 + (i * 7) + String.length d.name);
        })
  in
  let all () = List.concat_map pods world.deployments in
  let status pod = match pod.pod_health with Some (Crashing { reason; _ }) -> reason | Some (Restarted _) | None -> "Running" in
  let serving pod = match pod.pod_health with Some (Crashing _) -> `Down | Some (Restarted _) | None -> `Up in
  let in_namespace arguments (d : deployment) = Option.fold ~none:true ~some:(fun wanted -> wanted = "" || wanted = d.namespace) (By_fields.text arguments "namespace") in
  let labelled arguments (d : deployment) =
    Option.fold ~none:true ~some:(fun selector -> selector = "" || selector = "app=" ^ d.name || selector = "app.kubernetes.io/name=" ^ d.name) (By_fields.text arguments "labelSelector")
  in
  let find arguments =
    Result.bind (By_fields.given arguments "name") (fun wanted ->
        Option.to_result ~none:(Tool.unknown "pod" (`Named wanted))
          (List.find_opt (fun pod -> pod.pod_name = wanted && in_namespace arguments pod.deployment) (all ())))
  in
  let named arguments =
    Result.bind (By_fields.given arguments "name") (fun wanted ->
        Option.to_result ~none:(Tool.unknown "deployment" (`Named wanted)) (List.find_opt (fun d -> d.name = wanted && in_namespace arguments d) world.deployments))
  in
  let app_row pod =
    (Wire.kube_resource_row_to_json {
        name = pod.pod_name;
        namespace = pod.deployment.namespace;
        status = "Running";
        age = pod.pod_age;
        labels = ("app=" ^ pod.deployment.name ^ ",pod-template-hash=" ^ pod.deployment.hash);
        api_version = "v1";
        kind = "Pod";
      } :> Yojson.Safe.t)
  in
  let app_columns = `List (List.map (fun c -> `String c) [ "Name"; "Namespace"; "Status"; "Age"; "Labels"; "apiVersion"; "kind" ]) in
  let pod_row pod =
    (Wire.kube_pod_row_to_json {
        name = pod.pod_name;
        ready = (match serving pod with `Up -> "1/1" | `Down -> "0/1");
        status = (status pod);
        restarts = (if pod.restarts = 0 then "0" else Printf.sprintf "%d (%s ago)" pod.restarts (match serving pod with `Up -> "41m" | `Down -> "2m"));
        age = pod.pod_age;
        ip = pod.ip;
        node = pod.node;
        nominated_node = "<none>";
        readiness_gates = "<none>";
        namespace = pod.deployment.namespace;
      } :> Yojson.Safe.t)
  in
  let deployment_ready d = List.length (List.filter_map (fun pod -> match serving pod with `Up -> Some pod | `Down -> None) (pods d)) in
  let deployment_row d =
    let wanted = Option.value ~default:0 (Hashtbl.find_opt replicas d.name) in
    (Wire.kube_deployment_row_to_json {
        name = d.name;
        ready = (Printf.sprintf "%d/%d" (deployment_ready d) wanted);
        up_to_date = wanted;
        available = (deployment_ready d);
        age = d.age;
        namespace = d.namespace;
      } :> Yojson.Safe.t)
  in
  let deployment_object d =
    let wanted = Option.value ~default:0 (Hashtbl.find_opt replicas d.name) in
    let available = deployment_ready d in
    (Wire.kube_deployment_to_json {
        api_version = "apps/v1";
        kind = "Deployment";
        metadata = {
          name = d.name;
          namespace = d.namespace;
          labels = {
            app = d.name;
          };
          creation_timestamp = (stamp d.age);
          generation = 3;
        };
        spec = {
          replicas = wanted;
          selector = {
            match_labels = {
              app = d.name;
            };
          };
          strategy = {
            type_ = "RollingUpdate";
          };
          template = {
            metadata = {
              labels = {
                app = d.name;
              };
            };
            spec = {
              containers = Derived.Foreign.taken (`List [ (Wire.container_to_json {
                        name = d.name;
                        image = d.image;
                      } :> Yojson.Safe.t) ]);
            };
          };
        };
        status = {
          replicas = wanted;
          ready_replicas = available;
          available_replicas = available;
          updated_replicas = wanted;
          conditions = Derived.Foreign.taken (`List
                  [
                    (Wire.condition_to_json {
                        type_ = "Available";
                        status = (if available >= wanted then "True" else "False");
                        reason = (if available >= wanted then "MinimumReplicasAvailable" else "MinimumReplicasUnavailable");
                        message = (if available >= wanted then "Deployment has minimum availability." else "Deployment does not have minimum availability.");
                      } :> Yojson.Safe.t);
                  ]);
        };
      } :> Yojson.Safe.t)
  in
  let pod_object ({ deployment = d; pod_name = name; pod_health = health; restarts; pod_age = age; node; ip; _ } as pod) =
    let state =
      match health with
      | Some (Crashing { reason; _ }) -> (Wire.waiting_state_to_json {
          waiting = {
            reason = reason;
            message = ("back-off 5m0s restarting failed container=" ^ d.name ^ " pod=" ^ name);
          };
        } :> Yojson.Safe.t)
      | Some (Restarted _) | None -> (Wire.running_state_to_json {
          running = {
            started_at = (stamp age);
          };
        } :> Yojson.Safe.t)
    in
    let last =
      match health with
      | Some (Crashing { exit_code; _ }) -> (Wire.terminated_state_to_json {
          terminated = {
            reason = "Error";
            exit_code = exit_code;
            finished_at = clock;
          };
        } :> Yojson.Safe.t)
      | Some (Restarted _) -> (Wire.terminated_state_to_json {
          terminated = {
            reason = "OOMKilled";
            exit_code = 137;
            finished_at = (stamp "41m");
          };
        } :> Yojson.Safe.t)
      | None -> (empty ())
    in
    (Wire.kube_pod_to_json {
        api_version = "v1";
        kind = "Pod";
        metadata = {
          name = name;
          namespace = d.namespace;
          labels = {
            app = d.name;
            pod_template_hash = d.hash;
          };
          creation_timestamp = (stamp age);
          owner_references = Derived.Foreign.taken (`List [ (Wire.owner_reference_to_json {
                  api_version = "apps/v1";
                  kind = "ReplicaSet";
                  name = (d.name ^ "-" ^ d.hash);
                } :> Yojson.Safe.t) ]);
        };
        spec = {
          node_name = node;
          containers = Derived.Foreign.taken (`List [ (Wire.container_to_json {
            name = d.name;
            image = d.image;
          } :> Yojson.Safe.t) ]);
        };
        status = {
          phase = "Running";
          pod_ip = ip;
          start_time = (stamp age);
          container_statuses = Derived.Foreign.taken (`List
                  [
                    (Wire.container_status_to_json {
                        name = d.name;
                        image = d.image;
                        ready = (serving pod = `Up);
                        restart_count = restarts;
                        state = Derived.Foreign.taken (state);
                        last_state = Derived.Foreign.taken (last);
                      } :> Yojson.Safe.t);
                  ]);
        };
      } :> Yojson.Safe.t)
  in
  let resource arguments =
    Result.bind (By_fields.given arguments "apiVersion") (fun api ->
        Result.map (fun kind -> (api, kind)) (By_fields.given arguments "kind"))
  in
  let unsupported api kind = { Tool.code = "unsupported_resource"; id = Tool.Named (api ^ "/" ^ kind); text = "The demo cluster serves v1 Pod, v1 Namespace and apps/v1 Deployment" } in
  let namespace_field = By_fields.optional "namespace" `String "Namespace" in
  let deleted pod =
    let d = pod.deployment and i = pod.slot in
    incr made;
    Hashtbl.replace replaced (d.name, i) fresh.(!made mod Array.length fresh);
    `String "Pod deleted successfully"
  in
  [
    {
      By_fields.name = "namespaces_list";
      about = "List all the Kubernetes namespaces in the current cluster";
      access = Tool.Reads;
      fields = [ By_fields.optional "limit" `Integer "Maximum number of items to return" ];
      run =
        (fun _ ->
          Ok
            (Wire.kube_table_to_json {
                columns = Derived.Foreign.taken (app_columns);
                items = Derived.Foreign.taken (`List
                     (List.map
                        (fun (name, age) ->
                          (Wire.kube_namespaced_row_to_json {
                              name = name;
                              status = "Active";
                              age = age;
                              labels = ("kubernetes.io/metadata.name=" ^ name);
                              api_version = "v1";
                              kind = "Namespace";
                            } :> Yojson.Safe.t))
                        world.namespaces));
              } :> Yojson.Safe.t));
    };
    {
      name = "pods_list";
      about = "List all the Kubernetes pods in the current cluster from all namespaces";
      access = Tool.Reads;
      fields = [ By_fields.optional "labelSelector" `String "Kubernetes label selector (e.g. 'app=myapp')"; By_fields.optional "fieldSelector" `String "Kubernetes field selector" ];
      run =
        (fun arguments ->
          Ok
            (Wire.kube_table_to_json {
                columns = Derived.Foreign.taken (app_columns);
                items = Derived.Foreign.taken (`List (List.map app_row (List.filter (fun pod -> labelled arguments pod.deployment) (all ()))));
              } :> Yojson.Safe.t));
    };
    {
      name = "pods_list_in_namespace";
      about = "List all the Kubernetes pods in the specified namespace in the current cluster";
      access = Tool.Reads;
      fields = [ By_fields.required "namespace" `String "Namespace to list pods from"; By_fields.optional "labelSelector" `String "Kubernetes label selector" ];
      run =
        (fun arguments ->
          Result.map
            (fun _ ->
              (Wire.kube_table_to_json {
                  columns = Derived.Foreign.taken (app_columns);
                  items = Derived.Foreign.taken (`List (List.map app_row (List.filter (fun pod -> in_namespace arguments pod.deployment && labelled arguments pod.deployment) (all ()))));
                } :> Yojson.Safe.t))
            (By_fields.given arguments "namespace"));
    };
    {
      name = "pods_get";
      about = "Get a Kubernetes Pod in the current or provided namespace with the provided name";
      access = Tool.Reads;
      fields = [ By_fields.required "name" `String "Name of the Pod"; namespace_field ];
      run = (fun arguments -> Result.map pod_object (find arguments));
    };
    {
      name = "pods_log";
      about = "Get the logs of a Kubernetes Pod in the current or provided namespace with the provided name";
      access = Tool.Reads;
      fields =
        [
          By_fields.required "name" `String "Name of the Pod to get the logs from";
          namespace_field;
          By_fields.optional "container" `String "Name of the Pod container to get the logs from";
          By_fields.optional "previous" `Boolean "Return previous terminated container logs";
          By_fields.optional "tail" `Integer "Number of lines to retrieve from the end of the logs";
        ];
      run =
        (fun arguments ->
          Result.map
            (fun { deployment = d; _ } ->
              let lines = Option.value ~default:world.quiet (List.assoc_opt d.name world.logs) in
              let tail = By_fields.number arguments "tail" ~default:100 in
              `String (String.concat "\n" (List.filteri (fun i _ -> i >= List.length lines - tail) lines)))
            (find arguments));
    };
    {
      name = "pods_delete";
      about = "Delete a Kubernetes Pod in the current or provided namespace with the provided name";
      access = Tool.Changes;
      fields = [ By_fields.required "name" `String "Name of the Pod to delete"; namespace_field ];
      run = (fun arguments -> Result.map deleted (find arguments));
    };
    {
      name = "pods_top";
      about = "List the resource consumption (CPU and memory) as recorded by the Kubernetes Metrics Server for the specified Kubernetes Pods";
      access = Tool.Reads;
      fields = [ namespace_field; By_fields.optional "all_namespaces" `Boolean "Whether to include all namespaces"; By_fields.optional "name" `String "Name of the Pod" ];
      run =
        (fun arguments ->
          Ok
            (Wire.kube_table_to_json {
                columns = Derived.Foreign.taken (`List (List.map (fun c -> `String c) [ "Namespace"; "Name"; "CPU"; "Memory" ]));
                items = Derived.Foreign.taken (`List
                     (List.map
                        (fun ({ deployment = d; slot = i; pod_name = name; _ } as pod) ->
                          let weight = String.length d.name + (i * 3) in
                          (Wire.resource_usage_to_json {
                              namespace = d.namespace;
                              name = name;
                              cpu = (match serving pod with `Up -> Printf.sprintf "%dm" (weight * 7) | `Down -> "1m");
                              memory = (match serving pod with `Up -> Printf.sprintf "%dMi" (weight * 19) | `Down -> "12Mi");
                            } :> Yojson.Safe.t))
                        (List.filter
                           (fun { deployment = d; pod_name = name; _ } ->
                             (By_fields.flag arguments "all_namespaces" ~set:true ~unset:(in_namespace arguments d))
                             && Option.fold ~none:true ~some:(fun wanted -> wanted = name) (By_fields.text arguments "name"))
                           (all ()))));
              } :> Yojson.Safe.t));
    };
    {
      name = "events_list";
      about = "List all the Kubernetes events in the current cluster from all namespaces";
      access = Tool.Reads;
      fields = [ namespace_field ];
      run =
        (fun arguments ->
          let rows =
            List.filter_map
              (fun event ->
                Option.bind (List.find_opt (fun d -> d.name = event.about && in_namespace arguments d) world.deployments) (fun d ->
                    Option.map
                      (fun { pod_name = name; node; _ } ->
                        let filled =
                          List.fold_left
                            (fun text (key, value) ->
                              match String.split_on_char '{' text with
                              | [] -> text
                              | first :: rest ->
                                  first
                                  ^ String.concat ""
                                      (List.map
                                         (fun part ->
                                           if String.starts_with ~prefix:(key ^ "}") part then value ^ String.sub part (String.length key + 1) (String.length part - String.length key - 1)
                                           else "{" ^ part)
                                         rest))
                            event.message
                            [ ("pod", name); ("node", node) ]
                        in
                        (Wire.kube_event_to_json {
                            namespace = d.namespace;
                            timestamp = (stamp event.age);
                            type_ = (match event.severity with Normal -> "Normal" | Warning -> "Warning");
                            reason = event.reason;
                            involved_object = ("Pod/" ^ name);
                            message = (if event.count > 1 then Printf.sprintf "%s (x%d over %s)" filled event.count event.age else filled);
                          } :> Yojson.Safe.t))
                      (List.nth_opt (pods d) event.pod)))
              world.events
          in
          Ok (Wire.kube_table_to_json {
              columns = Derived.Foreign.taken (`List (List.map (fun c -> `String c) [ "Namespace"; "Timestamp"; "Type"; "Reason"; "InvolvedObject"; "Message" ]));
              items = Derived.Foreign.taken (`List rows);
            } :> Yojson.Safe.t));
    };
    {
      name = "resources_list";
      about = "List Kubernetes resources and objects in the current cluster by providing their apiVersion and kind and optionally the namespace and label selector";
      access = Tool.Reads;
      fields =
        [
          By_fields.required "apiVersion" `String "apiVersion of the resources (examples of valid apiVersion are: v1, apps/v1, networking.k8s.io/v1)";
          By_fields.required "kind" `String "kind of the resources (examples of valid kind are: Pod, Service, Deployment, Ingress)";
          namespace_field;
          By_fields.optional "labelSelector" `String "Optional Kubernetes label selector";
        ];
      run =
        (fun arguments ->
          Result.bind (resource arguments) (fun (api, kind) ->
              match (api, kind) with
              | "v1", "Pod" -> Ok (`List (List.map pod_row (List.filter (fun pod -> in_namespace arguments pod.deployment && labelled arguments pod.deployment) (all ()))))
              | "apps/v1", "Deployment" -> Ok (`List (List.map deployment_row (List.filter (fun d -> in_namespace arguments d && labelled arguments d) world.deployments)))
              | "v1", "Namespace" -> Ok (`List (List.map (fun (name, age) -> (Wire.kube_namespace_to_json {
                  name = name;
                  status = "Active";
                  age = age;
                } :> Yojson.Safe.t)) world.namespaces))
              | _ -> Error (unsupported api kind)));
    };
    {
      name = "resources_get";
      about = "Get a Kubernetes resource in the current cluster by providing its apiVersion, kind, optionally the namespace, and its name";
      access = Tool.Reads;
      fields = [ By_fields.required "apiVersion" `String "apiVersion of the resource"; By_fields.required "kind" `String "kind of the resource"; By_fields.required "name" `String "Name of the resource"; namespace_field ];
      run =
        (fun arguments ->
          Result.bind (resource arguments) (fun (api, kind) ->
              match (api, kind) with
              | "v1", "Pod" -> Result.map pod_object (find arguments)
              | "apps/v1", "Deployment" -> Result.map deployment_object (named arguments)
              | _ -> Error (unsupported api kind)));
    };
    {
      name = "resources_scale";
      about = "Get or update the scale of a Kubernetes resource in the current cluster by providing its apiVersion, kind, name, and optionally the namespace";
      access = Tool.Changes;
      fields =
        [
          By_fields.required "apiVersion" `String "apiVersion of the resource";
          By_fields.required "kind" `String "kind of the resource";
          By_fields.required "name" `String "Name of the resource";
          namespace_field;
          By_fields.optional "scale" `Integer "Optional scale to update the resource's replica count to; omit it to only read the scale";
        ];
      run =
        (fun arguments ->
          Result.bind (resource arguments) (fun (api, kind) ->
              match (api, kind) with
              | "apps/v1", "Deployment" ->
                  Result.bind (named arguments) (fun d ->
                      let set =
                        match By_fields.field arguments "scale" with
                        | None | Some `Null -> Ok ()
                        | _ ->
                            Result.bind (By_fields.given_number arguments "scale") (fun count ->
                                if count < 0 || count > Array.length suffixes then Error { Tool.code = "out_of_range"; id = Tool.Numbered count; text = "The demo cluster allows 0 to 8 replicas" }
                                else Ok (Hashtbl.replace replicas d.name count))
                      in
                      Result.map
                        (fun () ->
                          let count = Option.value ~default:0 (Hashtbl.find_opt replicas d.name) in
                          (Wire.kube_scaled_deployment_to_json {
                              api_version = "autoscaling/v1";
                              kind = "Scale";
                              metadata = {
                                name = d.name;
                                namespace = d.namespace;
                              };
                              spec = {
                                replicas = count;
                              };
                              status = {
                                replicas = count;
                                selector = ("app=" ^ d.name);
                              };
                            } :> Yojson.Safe.t))
                        set)
              | _ -> Error (unsupported api kind)));
    };
  ]

let postgres (world : World.Postgres.t) =
  let open World.Postgres in
  let tables = ref world.tables in
  let failure code id text = { Tool.code; id = Tool.Named id; text } in
  let named name = Option.to_result ~none:(failure "undefined_table" name ("relation \"" ^ name ^ "\" does not exist")) (List.find_opt (fun t -> t.table = name) !tables) in
  let tokens sql =
    let n = String.length sql in
    let rec read i acc =
      if i >= n then Ok (List.rev acc)
      else
        match sql.[i] with
        | ' ' | '\n' | '\t' | '\r' | ';' -> read (i + 1) acc
        | '\'' -> (
            match String.index_from_opt sql (i + 1) '\'' with
            | Some j -> read (j + 1) (`Text (String.sub sql (i + 1) (j - i - 1)) :: acc)
            | None -> Error (failure "syntax_error" sql "unterminated quoted string"))
        | '"' -> (
            match String.index_from_opt sql (i + 1) '"' with
            | Some j -> read (j + 1) (`Name (String.sub sql (i + 1) (j - i - 1)) :: acc)
            | None -> Error (failure "syntax_error" sql "unterminated quoted identifier"))
        | ('<' | '>' | '!') when i + 1 < n && (sql.[i + 1] = '=' || sql.[i + 1] = '>') -> read (i + 2) (`Symbol (String.sub sql i 2) :: acc)
        | (',' | '*' | '=' | '(' | ')' | '<' | '>') as c -> read (i + 1) (`Symbol (String.make 1 c) :: acc)
        | _ ->
            let j = ref i in
            while !j < n && not (String.contains " \n\t\r;,*=()<>!'\"" sql.[!j]) do
              incr j
            done;
            if !j = i then Error (failure "syntax_error" sql ("syntax error at " ^ String.make 1 sql.[i]))
            else
              let word = String.sub sql i (!j - i) in
              read !j ((match int_of_string_opt word with Some number -> `Number number | None -> `Name (String.lowercase_ascii word)) :: acc)
    in
    read 0 []
  in
  let shown value = match value with `String text -> text | `Int number -> string_of_int number | `Bool truth -> string_of_bool truth | `Null -> "" | other -> Yojson.Safe.to_string other in
  let literal token =
    match token with
    | `Text text -> Some (`String text)
    | `Number number -> Some (`Int number)
    | `Name "true" -> Some (`Bool true)
    | `Name "false" -> Some (`Bool false)
    | `Name "null" -> Some `Null
    | _ -> None
  in
  let column_of table name =
    Option.to_result
      ~none:(failure "undefined_column" name ("column \"" ^ name ^ "\" does not exist"))
      (List.find_index (fun c -> c.column = name) table.columns)
  in
  let matches pattern text =
    let pattern = String.lowercase_ascii pattern and text = String.lowercase_ascii text in
    let parts = String.split_on_char '%' pattern in
    let rec scan at parts =
      match parts with
      | [] -> true
      | [ last ] -> last = "" || (String.length text >= String.length last && String.ends_with ~suffix:last text && String.length text - String.length last >= at)
      | part :: rest -> (
          match Seq.find (fun i -> String.sub text i (String.length part) = part) (Seq.init (max 0 (String.length text - String.length part - at + 1)) (fun k -> at + k)) with
          | Some i -> scan (i + String.length part) rest
          | None -> false)
    in
    match parts with first :: _ when not (String.starts_with ~prefix:first text) -> false | _ -> scan 0 parts
  in
  let rec conditions table words =
    let rec condition column test rest =
      Result.bind (column_of table column) (fun index -> Result.map (fun (more, after) -> ((fun row -> test (List.nth row index)) :: more, after)) (continue rest))
    and continue rest = match rest with `Name "and" :: more -> conditions table more | _ -> Ok ([], rest) in
    match words with
    | `Name column :: `Name "is" :: `Name "null" :: rest -> condition column (fun value -> value = `Null) rest
    | `Name column :: `Name "is" :: `Name "not" :: `Name "null" :: rest -> condition column (fun value -> value <> `Null) rest
    | `Name column :: `Name ("like" | "ilike") :: `Text pattern :: rest -> condition column (fun value -> matches pattern (shown value)) rest
    | `Name column :: `Symbol op :: value :: rest -> (
        match literal value with
        | None -> Error (failure "syntax_error" column "expected a value after the operator")
        | Some wanted ->
            let order value = match (value, wanted) with `Int a, `Int b -> compare a b | _ -> compare (shown value) (shown wanted) in
            let test =
              match op with
              | "=" -> Some (fun value -> shown value = shown wanted && value <> `Null)
              | "<>" | "!=" -> Some (fun value -> shown value <> shown wanted && value <> `Null)
              | "<" -> Some (fun value -> order value < 0)
              | ">" -> Some (fun value -> order value > 0)
              | "<=" -> Some (fun value -> order value <= 0)
              | ">=" -> Some (fun value -> order value >= 0)
              | _ -> None
            in
            Option.fold ~none:(Error (failure "syntax_error" op ("operator does not exist: " ^ op))) ~some:(fun test -> condition column test rest) test)
    | _ -> Error (failure "syntax_error" "WHERE" "syntax error in WHERE")
  in
  let filtered table words =
    match words with
    | `Name "where" :: rest -> Result.map (fun (tests, after) -> (List.filter (fun row -> List.for_all (fun test -> test row) tests) table.rows, after)) (conditions table rest)
    | _ -> Ok (table.rows, words)
  in
  let select words =
    let rec projection words acc =
      match words with
      | `Name "from" :: `Name table :: rest -> Ok (List.rev acc, table, rest)
      | `Symbol "*" :: rest -> projection rest (`All :: acc)
      | `Name "count" :: `Symbol "(" :: `Symbol "*" :: `Symbol ")" :: rest -> projection rest (`Count :: acc)
      | `Name column :: rest -> projection rest (`Column column :: acc)
      | `Symbol "," :: rest -> projection rest acc
      | _ -> Error (failure "syntax_error" "SELECT" "syntax error in the select list")
    in
    Result.bind (projection words []) (fun (picked, name, rest) ->
        Result.bind (named name) (fun table ->
            let names = List.map (fun c -> c.column) table.columns in
            Result.bind (filtered table rest) (fun (rows, rest) ->
                let grouped, rest = match rest with `Name "group" :: `Name "by" :: `Name column :: more -> (Some column, more) | _ -> (None, rest) in
                let ordered, rest =
                  match rest with
                  | `Name "order" :: `Name "by" :: `Name column :: `Name "desc" :: more -> (Some (column, `Descending), more)
                  | `Name "order" :: `Name "by" :: `Name column :: `Name "asc" :: more | `Name "order" :: `Name "by" :: `Name column :: more -> (Some (column, `Ascending), more)
                  | _ -> (None, rest)
                in
                let limit, rest = match rest with `Name "limit" :: `Number n :: more -> (Some n, more) | _ -> (None, rest) in
                let offset, rest = match rest with `Name "offset" :: `Number n :: more -> (n, more) | _ -> (0, rest) in
                match rest with
                | _ :: _ -> Error (failure "syntax_error" name "the demo database understands SELECT … FROM … WHERE … GROUP BY … ORDER BY … LIMIT … OFFSET …")
                | [] ->
                    Result.bind
                      (Option.fold ~none:(Ok rows)
                         ~some:(fun (column, direction) ->
                           Result.map
                             (fun index ->
                               let sorted = List.stable_sort (fun a b -> compare (List.nth a index) (List.nth b index)) rows in
                               match direction with `Ascending -> sorted | `Descending -> List.rev sorted)
                             (column_of table column))
                         ordered)
                      (fun rows ->
                        let page items = List.filteri (fun i _ -> i >= offset && Option.fold ~none:true ~some:(fun n -> i < offset + n) limit) items in
                        match (grouped, picked) with
                        | Some column, _ ->
                            Result.map
                              (fun index ->
                                let values = List.sort_uniq compare (List.map (fun row -> List.nth row index) rows) in
                                `List
                                  (page
                                     (List.map
                                        (fun value -> keyed [ (column, value); ("count", `Int (List.length (List.filter (fun row -> List.nth row index = value) rows))) ])
                                        values)))
                              (column_of table column)
                        | None, [ `Count ] -> Ok (`List [ (Wire.postgres_count_to_json {
                            count = (List.length rows);
                          } :> Yojson.Safe.t) ])
                        | None, picked ->
                            Result.map
                              (fun columns -> `List (List.map (fun row -> keyed (List.map (fun (key, index) -> (key, List.nth row index)) columns)) (page rows)))
                              (List.fold_right
                                 (fun pick kept ->
                                   Result.bind kept (fun rest ->
                                       match pick with
                                       | `All -> Ok (List.mapi (fun i key -> (key, i)) names @ rest)
                                       | `Count -> Error (failure "grouping_error" "count" "count(*) needs GROUP BY next to other columns")
                                       | `Column column -> Result.map (fun index -> (column, index) :: rest) (column_of table column)))
                                 picked (Ok []))))))
  in
  let changed table rows = tables := List.map (fun t -> if t.table = table.table then { t with rows } else t) !tables in
  let update words =
    match words with
    | `Name name :: `Name "set" :: rest ->
        Result.bind (named name) (fun table ->
            let rec assignments words acc =
              match words with
              | `Name column :: `Symbol "=" :: value :: more -> (
                  match literal value with
                  | None -> Error (failure "syntax_error" column "expected a value")
                  | Some value -> Result.bind (column_of table column) (fun index -> match more with `Symbol "," :: more -> assignments more ((index, value) :: acc) | _ -> Ok ((index, value) :: acc, more)))
              | _ -> Error (failure "syntax_error" "SET" "syntax error in SET")
            in
            Result.bind (assignments rest []) (fun (sets, rest) ->
                Result.bind (filtered table rest) (fun (hit, _) ->
                    changed table (List.map (fun row -> if List.memq row hit then List.mapi (fun i value -> Option.value ~default:value (List.assoc_opt i sets)) row else row) table.rows);
                    Ok (`List []))))
    | _ -> Error (failure "syntax_error" "UPDATE" "syntax error in UPDATE")
  in
  let delete words =
    match words with
    | `Name "from" :: `Name name :: rest ->
        Result.bind (named name) (fun table ->
            Result.map
              (fun (hit, _) ->
                changed table (List.filter (fun row -> not (List.memq row hit)) table.rows);
                `List [])
              (filtered table rest))
    | _ -> Error (failure "syntax_error" "DELETE" "syntax error in DELETE")
  in
  let statement sql =
    Result.bind (tokens sql) (fun words ->
        match words with
        | `Name "select" :: rest -> Result.map (fun rows -> (`Select, rows)) (select rest)
        | `Name "update" :: rest -> Result.map (fun rows -> (`Change, rows)) (update rest)
        | `Name "delete" :: rest -> Result.map (fun rows -> (`Change, rows)) (delete rest)
        | _ -> Error (failure "syntax_error" sql "the demo database runs SELECT, UPDATE and DELETE"))
  in
  let constraint_kind index = match index.uniqueness with Primary -> "PRIMARY KEY" | Unique -> "UNIQUE" | Lookup -> "" in
  let definition table index =
    Printf.sprintf "CREATE %sINDEX %s ON public.%s USING btree (%s)" (match index.uniqueness with Primary | Unique -> "UNIQUE " | Lookup -> "") index.index table.table (String.concat ", " index.on)
  in
  let scans table index = (String.length table.table * 1931 + String.length index.index * 377 + List.length table.rows * 59) mod 90_000 in
  let schema = `String "public" in
  [
    {
      By_fields.name = "list_tables";
      about = "Lists detailed schema information (object type, columns, constraints, indexes, triggers, owner, comment) as JSON for user-created tables of " ^ world.database ^ ".";
      access = Tool.Reads;
      fields =
        [
          By_fields.optional "table_names" `String "Optional: A comma-separated list of table names. If empty, details for all tables will be listed.";
          By_fields.optional "output_format" `String "Optional: Use 'simple' for names only or 'detailed' for full info.";
        ];
      run =
        (fun arguments ->
          let wanted = List.filter (fun name -> name <> "") (List.map String.trim (String.split_on_char ',' (Option.value ~default:"" (By_fields.text arguments "table_names")))) in
          let shown = List.filter (fun t -> wanted = [] || List.mem t.table wanted) (List.sort (fun a b -> compare a.table b.table) !tables) in
          match By_fields.text arguments "output_format" with
          | Some ("simple" | "detailed") | None ->
              Ok
                (`List
                   (List.map
                      (fun table ->
                        let details =
                          if By_fields.text arguments "output_format" = Some "simple" then (Wire.postgres_object_name_to_json {
                              name = table.table;
                            } :> Yojson.Safe.t)
                          else
                            (Wire.postgres_description_to_json {
                                schema_name = Derived.Foreign.taken (schema);
                                object_name = table.table;
                                object_type = "TABLE";
                                owner = world.database;
                                comment = ();
                                columns = Derived.Foreign.taken (`List
                                    (List.mapi
                                       (fun i c ->
                                         (Wire.postgres_column_to_json {
                                             column_name = c.column;
                                             data_type = c.kind;
                                             ordinal_position = (i + 1);
                                             is_not_nullable = (c.nullability = Not_null);
                                             column_default = Derived.Foreign.taken (Option.fold ~none:`Null ~some:(fun d -> `String d) c.default);
                                             column_comment = ();
                                           } :> Yojson.Safe.t))
                                       table.columns));
                                constraints = Derived.Foreign.taken (`List
                                    (List.filter_map
                                       (fun index ->
                                         match index.uniqueness with
                                         | Lookup -> None
                                         | Primary | Unique ->
                                             Some
                                               (Wire.postgres_constraint_to_json {
                                                   constraint_name = index.index;
                                                   constraint_type = (constraint_kind index);
                                                   constraint_definition = (constraint_kind index ^ " (" ^ String.concat ", " index.on ^ ")");
                                                   constraint_columns = Derived.Foreign.taken (`List (List.map (fun c -> `String c) index.on));
                                                   foreign_key_referenced_table = ();
                                                   foreign_key_referenced_columns = ();
                                                 } :> Yojson.Safe.t))
                                       table.indexes
                                    @ List.map
                                        (fun r ->
                                          (Wire.postgres_foreign_key_to_json {
                                              constraint_name = r.constraint_name;
                                              constraint_type = "FOREIGN KEY";
                                              constraint_definition = (Printf.sprintf "FOREIGN KEY (%s) REFERENCES %s(%s) ON UPDATE CASCADE ON DELETE CASCADE" r.from r.target r.target_column);
                                              constraint_columns = Derived.Foreign.taken (`List [ `String r.from ]);
                                              foreign_key_referenced_table = r.target;
                                              foreign_key_referenced_columns = Derived.Foreign.taken (`List [ `String r.target_column ]);
                                            } :> Yojson.Safe.t))
                                        table.references));
                                indexes = Derived.Foreign.taken (`List
                                    (List.map
                                       (fun index ->
                                         (Wire.postgres_index_to_json {
                                             index_name = index.index;
                                             index_definition = (definition table index);
                                             is_unique = (index.uniqueness <> Lookup);
                                             is_primary = (index.uniqueness = Primary);
                                             index_method = "btree";
                                             index_columns = Derived.Foreign.taken (`List (List.map (fun c -> `String c) index.on));
                                           } :> Yojson.Safe.t))
                                       table.indexes));
                                triggers = Derived.Foreign.taken (`List []);
                              } :> Yojson.Safe.t)
                        in
                        (Wire.postgres_object_to_json {
                            schema_name = Derived.Foreign.taken (schema);
                            object_name = table.table;
                            object_details = Derived.Foreign.taken (details);
                          } :> Yojson.Safe.t))
                      shown))
          | Some other -> Error (failure "invalid_output_format" other "output_format must be 'simple' or 'detailed'"));
    };
    {
      name = "list_indexes";
      about = "Lists available user indexes in the database, with their size and usage.";
      access = Tool.Reads;
      fields =
        [
          By_fields.optional "schema_name" `String "Optional: a text to filter results by schema name.";
          By_fields.optional "table_name" `String "Optional: a text to filter results by table name.";
          By_fields.optional "index_name" `String "Optional: a text to filter results by index name.";
          By_fields.optional "only_unused" `Boolean "Optional: If true, only returns indexes that have never been used.";
          By_fields.optional "limit" `Integer "Optional: The maximum number of rows to return. Default is 50";
        ];
      run =
        (fun arguments ->
          let keeps key value = Option.fold ~none:true ~some:(fun wanted -> wanted = "" || wanted = value) (By_fields.text arguments key) in
          let rows =
            List.concat_map
              (fun table ->
                List.map
                  (fun index ->
                    let used = scans table index in
                    (table, index, used))
                  table.indexes)
              !tables
            |> List.filter (fun (table, index, used) ->
                   keeps "table_name" table.table && keeps "index_name" index.index && keeps "schema_name" "public"
                   && By_fields.flag arguments "only_unused" ~set:(used = 0) ~unset:true)
            |> List.filteri (fun i _ -> i < By_fields.number arguments "limit" ~default:50)
          in
          Ok
            (`List
               (List.map
                  (fun (table, index, used) ->
                    (Wire.postgres_index_stats_to_json {
                        schema_name = Derived.Foreign.taken (schema);
                        table_name = table.table;
                        index_name = index.index;
                        index_type = "btree";
                        is_unique = (index.uniqueness <> Lookup);
                        is_primary = (index.uniqueness = Primary);
                        index_definition = (definition table index);
                        index_size_bytes = (16384 + (List.length table.rows * 8192));
                        index_scans = used;
                        tuples_read = (used * 3);
                        tuples_fetched = (used * 2);
                        is_used = (used > 0);
                      } :> Yojson.Safe.t))
                  rows)));
    };
    {
      name = "list_table_stats";
      about = "Lists table statistics: size, scans, live and dead rows, and maintenance times.";
      access = Tool.Reads;
      fields =
        [
          By_fields.optional "schema_name" `String "Optional: A specific schema name to filter by";
          By_fields.optional "table_name" `String "Optional: A specific table name to filter by";
          By_fields.optional "owner" `String "Optional: A specific owner to filter by";
          By_fields.optional "sort_by" `String "Optional: The column to sort by";
          By_fields.optional "limit" `Integer "Optional: The maximum number of results to return";
        ];
      run =
        (fun arguments ->
          Ok
            (`List
               (List.filter_map
                  (fun table ->
                    if Option.fold ~none:false ~some:(fun wanted -> wanted <> table.table) (By_fields.text arguments "table_name") then None
                    else
                      let live = List.length table.rows in
                      let seq = 40 + (live * 13) and idx = List.fold_left (fun sum index -> sum + scans table index) 0 table.indexes in
                      Some
                        (Wire.postgres_table_stats_to_json {
                            schema_name = Derived.Foreign.taken (schema);
                            table_name = table.table;
                            owner = world.database;
                            total_size_bytes = (24576 + (live * 8192));
                            seq_scan = seq;
                            idx_scan = idx;
                            idx_scan_ratio_percent = (if seq + idx = 0 then 0. else Float.round (float_of_int idx *. 10000. /. float_of_int (seq + idx)) /. 100.);
                            live_rows = live;
                            dead_rows = (live / 3);
                            dead_row_ratio_percent = (if live = 0 then 0. else Float.round (float_of_int (live / 3) *. 10000. /. float_of_int live) /. 100.);
                            n_tup_ins = live;
                            n_tup_upd = (live * 2);
                            n_tup_del = 0;
                            last_vacuum = ();
                            last_autovacuum = "2026-11-18 06:12:40+00";
                            last_autoanalyze = "2026-11-18 08:41:02+00";
                          } :> Yojson.Safe.t))
                  !tables)));
    };
    {
      name = "database_overview";
      about = "Fetches the current state of the PostgreSQL server: version, whether it is a replica, uptime and connections.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`List
               [
                 (Wire.postgres_connection_stats_to_json {
                     pg_version = world.version;
                     is_replica = false;
                     uptime = "12 days 03:14:09.52";
                     max_connections = 100;
                     current_connections = 92;
                     active_connections = 37;
                     pct_connections_used = 92.0;
                   } :> Yojson.Safe.t);
               ]));
    };
    {
      name = "get_query_plan";
      about = "Generate the execution plan of a statement (EXPLAIN in JSON).";
      access = Tool.Reads;
      fields = [ By_fields.required "query" `String "The SQL statement for which you want to generate plan (omit the EXPLAIN keyword)." ];
      run =
        (fun arguments ->
          Result.bind (By_fields.given arguments "query") (fun query ->
              Result.bind (tokens query) (fun words ->
                  let rec from words = match words with `Name "from" :: `Name table :: rest -> Some (table, rest) | _ :: rest -> from rest | [] -> None in
                  match from words with
                  | None -> Error (failure "syntax_error" query "no FROM clause to plan")
                  | Some (name, rest) ->
                      Result.map
                        (fun table ->
                          let filter = match rest with `Name "where" :: `Name column :: _ -> Some column | _ -> None in
                          let index = Option.bind filter (fun column -> List.find_opt (fun index -> List.nth_opt index.on 0 = Some column) table.indexes) in
                          let rows = List.length table.rows in
                          let node =
                            match (index, filter) with
                            | Some index, Some column ->
                                [
                                  ("Node Type", `String "Index Scan");
                                  ("Relation Name", `String table.table);
                                  ("Index Name", `String index.index);
                                  ("Startup Cost", `Float 0.15);
                                  ("Total Cost", `Float 8.17);
                                  ("Plan Rows", `Int 1);
                                  ("Index Cond", `String (Printf.sprintf "(%s = $1)" column));
                                ]
                            | None, Some column ->
                                [
                                  ("Node Type", `String "Seq Scan");
                                  ("Relation Name", `String table.table);
                                  ("Startup Cost", `Float 0.);
                                  ("Total Cost", `Float (float_of_int (rows * 2) +. 1.));
                                  ("Plan Rows", `Int (max 1 (rows / 4)));
                                  ("Filter", `String (Printf.sprintf "(%s = $1)" column));
                                ]
                            | _ ->
                                [ ("Node Type", `String "Seq Scan"); ("Relation Name", `String table.table); ("Startup Cost", `Float 0.); ("Total Cost", `Float (float_of_int rows +. 1.)); ("Plan Rows", `Int rows) ]
                          in
                          `List [ (Wire.postgres_query_plan_to_json {
                              query_plan = Derived.Foreign.taken (`List [ (Wire.postgres_plan_to_json {
                              plan = Derived.Foreign.taken (keyed node);
                            } :> Yojson.Safe.t) ]);
                            } :> Yojson.Safe.t) ])
                        (named name))));
    };
    {
      name = "execute_sql";
      about = "Use this tool to execute a single SQL statement. The demo database runs SELECT (WHERE, GROUP BY, ORDER BY, LIMIT, OFFSET), UPDATE and DELETE.";
      access = Tool.Changes;
      fields = [ By_fields.required "sql" `String "The sql to execute." ];
      run = (fun arguments -> Result.bind (By_fields.given arguments "sql") (fun sql -> Result.map snd (statement sql)));
    };
  ]

let aws (world : World.Aws.t) =
  let states = Hashtbl.of_seq (List.to_seq (List.map (fun id -> (id, "stopped")) world.stopped)) in
  let state id = Option.value ~default:"running" (Hashtbl.find_opt states id) in
  let failure code id text = { Tool.code; id = Tool.Named id; text } in
  let instance (id, name, kind, zone, _) =
    (Wire.ec2_instance_to_json {
        instance_id = id;
        instance_type = kind;
        state = {
          code = (match state id with "running" -> 16 | "pending" -> 0 | "stopping" -> 64 | _ -> 80);
          name = (state id);
        };
        placement = {
          availability_zone = zone;
        };
        private_ip_address = (Printf.sprintf "10.0.%d.%d" (Char.code zone.[String.length zone - 1] - 96) (10 + (Hashtbl.hash id mod 200)));
        launch_time = "2026-11-06T07:12:00Z";
        tags = Derived.Foreign.taken (`List [ (Wire.aws_tag_to_json {
            key = "Name";
            value = name;
          } :> Yojson.Safe.t) ]);
      } :> Yojson.Safe.t)
  in
  let ids params =
    match By_fields.field params "InstanceIds" with
    | Some (`List (_ :: _ as given)) ->
        List.fold_right
          (fun id found ->
            Result.bind found (fun rest ->
                match id with
                | `String id when List.exists (fun (known, _, _, _, _) -> known = id) world.instances -> Ok (id :: rest)
                | other -> Error (failure "InvalidInstanceID.NotFound" (Yojson.Safe.to_string other) "The instance ID does not exist")))
          given (Ok [])
    | _ -> Error (failure "MissingParameter" "InstanceIds" "The request must contain the parameter InstanceIds")
  in
  let moved params key ~from ~into =
    Result.map
      (fun found ->
        let changes =
          List.map
            (fun id ->
              let before = state id in
              if List.mem before from then Hashtbl.replace states id into;
              (Wire.instance_state_change_to_json {
                  instance_id = id;
                  previous_state = {
                    name = before;
                  };
                  current_state = {
                    name = (state id);
                  };
                } :> Yojson.Safe.t))
            found
        in
        keyed [ (key, `List changes) ])
      (ids params)
  in
  let alarm (name, alarm_state, namespace, metric, threshold, since) =
    let comparison, limit =
      match String.split_on_char ' ' threshold with
      | op :: number :: _ ->
          ( (match op with "<" -> "LessThanThreshold" | ">=" -> "GreaterThanOrEqualToThreshold" | "<=" -> "LessThanOrEqualToThreshold" | _ -> "GreaterThanThreshold"),
            Scanf.sscanf_opt number "%f" Fun.id |> Option.value ~default:0. )
      | _ -> ("GreaterThanThreshold", 0.)
    in
    (Wire.cloudwatch_alarm_to_json {
        alarm_name = name;
        alarm_description = (metric ^ " " ^ threshold);
        state_value = alarm_state;
        state_updated_timestamp = ("2026-11-18T" ^ since ^ ":00Z");
        state_reason = (if alarm_state = "ALARM" then "Threshold Crossed: 1 datapoint was " ^ threshold else "Insufficient Data: 1 datapoint was unknown");
        namespace = namespace;
        metric_name = metric;
        comparison_operator = comparison;
        threshold = limit;
        period = 300;
        evaluation_periods = 1;
      } :> Yojson.Safe.t)
  in
  let operation service name params =
    match (String.lowercase_ascii service, name) with
    | "sts", "GetCallerIdentity" ->
        Ok (Wire.aws_identity_to_json {
            account = world.account_id;
            arn = ("arn:aws:iam::" ^ world.account_id ^ ":user/" ^ world.account);
            user_id = "AIDAEXAMPLETEAIDE";
          } :> Yojson.Safe.t)
    | "ec2", "DescribeInstances" -> Ok (Wire.ec2_reservations_to_json {
        reservations = Derived.Foreign.taken (`List [ (Wire.ec2_reservation_to_json {
        reservation_id = "r-0demo";
        instances = Derived.Foreign.taken (`List (List.map instance world.instances));
      } :> Yojson.Safe.t) ]);
      } :> Yojson.Safe.t)
    | "ec2", "StartInstances" -> moved params "StartingInstances" ~from:[ "stopped" ] ~into:"running"
    | "ec2", "StopInstances" -> moved params "StoppingInstances" ~from:[ "running" ] ~into:"stopped"
    | "ec2", "RebootInstances" -> Result.map (fun _ -> (empty ())) (ids params)
    | "cloudwatch", "DescribeAlarms" ->
        let wanted = By_fields.text params "StateValue" in
        Ok (Wire.cloudwatch_alarms_to_json {
            metric_alarms = Derived.Foreign.taken (`List (List.map alarm (List.filter (fun (_, s, _, _, _, _) -> Option.fold ~none:true ~some:(fun w -> w = s) wanted) world.alarms)));
          } :> Yojson.Safe.t)
    | "cloudwatch", "GetMetricStatistics" ->
        let fallback, others = world.metrics in
        let asked = By_fields.text params "MetricName" in
        let _, _, metric, unit, values =
          Option.value ~default:fallback (Option.bind asked (fun asked -> List.find_opt (fun (_, _, metric, _, _) -> metric = asked) (fallback :: others)))
        in
        Ok
          (Wire.cloudwatch_series_to_json {
              label = metric;
              datapoints = Derived.Foreign.taken (`List
                   (List.mapi
                      (fun i value ->
                        (Wire.cloudwatch_point_to_json {
                            timestamp = (Printf.sprintf "2026-11-18T%02d:%02d:00Z" (8 + (i / 6)) (i mod 6 * 10));
                            average = value;
                            unit = unit;
                          } :> Yojson.Safe.t))
                      values));
            } :> Yojson.Safe.t)
    | "cloudwatch", "ListMetrics" ->
        let fallback, others = world.metrics in
        Ok
          (Wire.cloudwatch_metrics_to_json {
              metrics = Derived.Foreign.taken (`List (List.map (fun (_, namespace, metric, _, _) -> (Wire.cloudwatch_metric_to_json {
                 namespace = namespace;
                 metric_name = metric;
                 dimensions = Derived.Foreign.taken (`List []);
               } :> Yojson.Safe.t)) (fallback :: others)));
            } :> Yojson.Safe.t)
    | "lambda", "ListFunctions" ->
        Ok
          (Wire.aws_functions_to_json {
              functions = Derived.Foreign.taken (`List
                   (List.map
                      (fun (f : World.Aws.lambda) ->
                        (Wire.aws_function_to_json {
                            function_name = f.function_name;
                            function_arn = (String.concat ":" [ "arn:aws:lambda"; world.region; world.account_id; "function"; f.function_name ]);
                            runtime = f.runtime;
                            memory_size = f.memory;
                            timeout = f.timeout;
                            last_modified = f.modified;
                          } :> Yojson.Safe.t))
                      world.functions));
            } :> Yojson.Safe.t)
    | "s3", "ListBuckets" ->
        Ok (Wire.s3_buckets_to_json {
            buckets = Derived.Foreign.taken (`List (List.map (fun (b : World.Aws.bucket) -> (Wire.s3_bucket_to_json {
            name = b.bucket;
            creation_date = b.created;
          } :> Yojson.Safe.t)) world.buckets));
          } :> Yojson.Safe.t)
    | _ -> Error (failure "unsupported_operation" (service ^ ":" ^ name) "The demo account answers a few EC2, CloudWatch, Lambda, S3 and STS operations")
  in
  let calls code =
    let n = String.length code in
    let find_from i needle =
      let m = String.length needle in
      let rec at j = if j + m > n then None else if String.sub code j m = needle then Some j else at (j + 1) in
      at i
    in
    let quoted text key =
      let needle = key ^ "=\"" in
      let m = String.length needle in
      let rec at j = if j + m > String.length text then None else if String.sub text j m = needle then Some (j + m) else at (j + 1) in
      Option.bind (at 0) (fun start -> Option.map (fun stop -> String.sub text start (stop - start)) (String.index_from_opt text start '"'))
    in
    let rec closing i depth = if i >= n then None else match code.[i] with '(' -> closing (i + 1) (depth + 1) | ')' -> if depth = 0 then Some i else closing (i + 1) (depth - 1) | _ -> closing (i + 1) depth in
    let key_before start =
      let line_start = match String.rindex_from_opt code (max 0 (start - 1)) '\n' with Some j -> j + 1 | None -> 0 in
      let line = String.sub code line_start (start - line_start) in
      match String.split_on_char '"' line with [ _; key; rest ] when String.contains rest ':' -> Some key | _ -> None
    in
    let rec scan i found =
      match find_from i "call_boto3(" with
      | None -> Ok (List.rev found)
      | Some start -> (
          let inside = start + String.length "call_boto3(" in
          match closing inside 0 with
          | None -> Error (failure "SyntaxError" "call_boto3" "'(' was never closed")
          | Some stop -> (
              let arguments = String.sub code inside (stop - inside) in
              let params =
                Option.fold ~none:(Ok ((empty ())))
                  ~some:(fun at ->
                    let text = String.sub arguments (at + 7) (String.length arguments - at - 7) in
                    match Yojson.Safe.from_string (String.trim text) with
                    | json -> Ok json
                    | exception Yojson.Json_error _ -> (
                        match String.rindex_opt text '}' with
                        | Some last -> (
                            match Yojson.Safe.from_string (String.sub text 0 (last + 1)) with
                            | json -> Ok json
                            | exception Yojson.Json_error report -> Error (failure "SyntaxError" "params" report))
                        | None -> Error (failure "SyntaxError" "params" "params must be a dict literal")))
                  (let needle = "params=" in
                   let m = String.length needle in
                   let rec at j = if j + m > String.length arguments then None else if String.sub arguments j m = needle then Some j else at (j + 1) in
                   at 0)
              in
              match (quoted arguments "service_name", quoted arguments "operation_name", params) with
              | Some service, Some name, Ok params -> scan (stop + 1) ((key_before start, service, name, params) :: found)
              | _, _, Error problem -> Error problem
              | None, _, _ | _, None, _ -> Error (failure "TypeError" "call_boto3" "call_boto3 needs service_name and operation_name as string literals")))
    in
    scan 0 []
  in
  [
    {
      By_fields.name = "aws___list_regions";
      about = "Retrieve a list of all AWS regions, including their identifiers and names.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (Wire.aws_regions_to_json {
                regions = Derived.Foreign.taken (`List
                     (List.map
                        (fun (id, name) -> (Wire.aws_region_to_json {
                            region_id = id;
                            region_long_name = name;
                          } :> Yojson.Safe.t))
                        [ ("us-east-1", "US East (N. Virginia)"); ("us-west-2", "US West (Oregon)"); ("eu-central-1", "Europe (Frankfurt)"); ("eu-west-1", "Europe (Ireland)"); ("ap-northeast-1", "Asia Pacific (Tokyo)") ]));
              } :> Yojson.Safe.t));
    };
    {
      name = "aws___run_script";
      about =
        "Execute Python code with AWS API access via `await call_boto3(service_name=..., operation_name=..., params={...})`. The demo account runs scripts whose result is one call_boto3 call, or a dict of them, with string-literal names and a JSON dict of params.";
      access = Tool.Changes;
      fields = [ By_fields.required "code" `String "Python code to execute" ];
      run =
        (fun arguments ->
          Result.bind (By_fields.given arguments "code") (fun code ->
              Result.bind (calls code) (fun found ->
                  let answers =
                    List.fold_right
                      (fun (key, service, name, params) rest -> Result.bind rest (fun rest -> Result.map (fun answer -> (key, service, name, answer) :: rest) (operation service name params)))
                      found (Ok [])
                  in
                  Result.bind answers (fun answers ->
                      let api_calls =
                        `List (List.map (fun (_, service, name, _) -> (Wire.aws_call_to_json {
                            service_name = service;
                            operation_name = name;
                            region_name = world.region;
                            status = "success";
                          } :> Yojson.Safe.t)) answers)
                      in
                      match answers with
                      | [] -> Error (failure "no_api_calls" "call_boto3" "The script calls no AWS API")
                      | [ (None, _, _, answer) ] -> Ok (Wire.aws_result_to_json {
                          return_value = Derived.Foreign.taken (answer);
                          api_calls = Derived.Foreign.taken (api_calls);
                        } :> Yojson.Safe.t)
                      | several ->
                          Ok
                            (Wire.aws_results_to_json {
                                return_value = Derived.Foreign.taken (keyed (List.mapi (fun i (key, _, _, answer) -> (Option.value ~default:(string_of_int i) key, answer)) several));
                                api_calls = Derived.Foreign.taken (api_calls);
                              } :> Yojson.Safe.t)))));
    };
  ]

let cloudflare { World.Cloudflare.zones; requests; errors; workers } =
  let ((_, main, _, traffic, _) as first), others = zones in
  let purged = Hashtbl.create 5 in
  let zone (id, name, plan, requests, threats) =
    (Wire.cloudflare_zone_to_json {
        id = id;
        name = name;
        status = "active";
        plan = plan;
        requests = requests;
        threats = threats;
        last_purge = (Option.value ~default:"yesterday 18:12" (Hashtbl.find_opt purged name));
      } :> Yojson.Safe.t)
  in
  let found name = Option.to_result ~none:(Tool.unknown "zone" (`Named name)) (List.find_opt (fun (_, n, _, _, _) -> n = name) (first :: others)) in
  [
    {
      By_fields.name = "zones_list";
      about = "Zones of the account with traffic for the last day.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (Wire.cloudflare_zones_to_json {
          zones = Derived.Foreign.taken (`List (List.map zone (first :: others)));
        } :> Yojson.Safe.t));
    };
    {
      name = "get_zone_analytics";
      about = "Zone requests and 5xx over two hours in 10-minute steps.";
      access = Tool.Reads;
      fields = [ By_fields.optional "zone" `String ("Domain, " ^ main ^ " by default") ];
      run =
        (fun arguments ->
          let name = Option.value ~default:main (By_fields.text arguments "zone") in
          Result.map
            (fun (_, _, _, daily, _) ->
              let scaled values = List.map (fun value -> Float.round (value *. float_of_int daily /. float_of_int traffic)) values in
              (Wire.cloudflare_analytics_to_json {
                  zone = name;
                  requests = Derived.Foreign.taken (series ~start:(8, 0) ~step:10 (scaled requests));
                  errors = Derived.Foreign.taken (series ~start:(8, 0) ~step:10 (scaled errors));
                } :> Yojson.Safe.t))
            (found name));
    };
    {
      name = "workers_list";
      about = "Cloudflare Workers in the account.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (Wire.cloudflare_workers_to_json {
                workers = Derived.Foreign.taken (`List
                     (List.map
                        (fun (name, route, requests, errors, updated) ->
                          (Wire.cloudflare_worker_to_json {
                              name = name;
                              route = route;
                              requests = requests;
                              errors = errors;
                              updated = updated;
                            } :> Yojson.Safe.t))
                        workers));
              } :> Yojson.Safe.t));
    };
    {
      name = "purge_cache";
      about = "Purge a zone's cache entirely or for one path.";
      access = Tool.Changes;
      fields = [ By_fields.required "zone" `String "Domain"; By_fields.optional "path" `String "Path; without it, the whole cache" ];
      run =
        (fun arguments ->
          Result.bind (By_fields.given arguments "zone") (fun name ->
              Result.map
                (fun chosen ->
                  Hashtbl.replace purged name (clock ());
                  (Wire.cloudflare_purge_to_json {
                      zone = Derived.Foreign.taken (zone chosen);
                      purged = (Option.value ~default:"everything" (By_fields.text arguments "path"));
                    } :> Yojson.Safe.t))
                (found name)));
    };
  ]

let actions { World.Actions.repository; runs; run_states; jobs; job_states; failures } =
  let run_states = Hashtbl.of_seq (List.to_seq run_states) in
  let job_states = Hashtbl.of_seq (List.to_seq job_states) in
  let run (id, name, branch, pr, event, actor, duration, started) =
    let status, conclusion =
      match Option.value ~default:`Queued (Hashtbl.find_opt run_states id) with
      | `Queued -> ("queued", `Null)
      | `In_progress -> ("in_progress", `Null)
      | `Success -> ("completed", `String "success")
      | `Failure -> ("completed", `String "failure")
      | `Cancelled -> ("completed", `String "cancelled")
    in
    (Wire.actions_run_to_json {
        id = id;
        name = name;
        branch = branch;
        pr = Derived.Foreign.taken (Option.fold ~none:`Null ~some:(fun number -> `Int number) pr);
        event = event;
        status = status;
        conclusion = Derived.Foreign.taken (conclusion);
        actor = actor;
        duration = duration;
        started = started;
      } :> Yojson.Safe.t)
  in
  let job (id, _, name, duration) =
    let status, conclusion, step =
      match Option.value ~default:`Queued (Hashtbl.find_opt job_states id) with
      | `Queued -> ("queued", `Null, `Null)
      | `In_progress -> ("in_progress", `Null, `Null)
      | `Success -> ("completed", `String "success", `Null)
      | `Failed_at step -> ("completed", `String "failure", `String step)
    in
    (Wire.actions_job_to_json {
        id = id;
        name = name;
        status = status;
        conclusion = Derived.Foreign.taken (conclusion);
        duration = duration;
        failed_step = Derived.Foreign.taken (step);
      } :> Yojson.Safe.t)
  in
  let found arguments =
    Result.bind (By_fields.given_number arguments "run_id") (fun id ->
        Option.to_result ~none:(Tool.unknown "run" (`Numbered id)) (List.find_opt (fun (i, _, _, _, _, _, _, _) -> i = id) runs))
  in
  [
    {
      By_fields.name = "list_workflow_runs";
      about = "GitHub Actions runs in " ^ repository ^ ", newest first.";
      access = Tool.Reads;
      fields = [ By_fields.optional "branch" `String "Branch, e.g. main" ];
      run =
        (fun arguments ->
          let keeps (_, _, branch, _, _, _, _, _) = Option.fold ~none:true ~some:(fun wanted -> wanted = branch) (By_fields.text arguments "branch") in
          Ok (Wire.actions_runs_to_json {
              workflow_runs = Derived.Foreign.taken (`List (List.map run (List.filter keeps runs)));
            } :> Yojson.Safe.t));
    };
    {
      name = "list_workflow_jobs";
      about = "Jobs of one run.";
      access = Tool.Reads;
      fields = [ By_fields.required "run_id" `Integer "Run id" ];
      run =
        (fun arguments ->
          Result.map
            (fun (id, _, _, _, _, _, _, _) -> (Wire.actions_jobs_to_json {
                jobs = Derived.Foreign.taken (`List (List.map job (List.filter (fun (_, owner, _, _) -> owner = id) jobs)));
              } :> Yojson.Safe.t))
            (found arguments));
    };
    {
      name = "get_job_logs";
      about = "Job log.";
      access = Tool.Reads;
      fields = [ By_fields.required "job_id" `Integer "Job id" ];
      run =
        (fun arguments ->
          Result.bind (By_fields.given_number arguments "job_id") (fun id ->
              Option.to_result ~none:(Tool.unknown "job" (`Numbered id))
                (Option.map
                   (fun (_, _, name, _) ->
                     let lines =
                       match Option.value ~default:`Queued (Hashtbl.find_opt job_states id) with
                       | `Failed_at step -> Option.value ~default:[ "Running " ^ step; "Failed" ] (List.assoc_opt step failures)
                       | `Success -> [ "Running " ^ name; "All checks passed" ]
                       | `In_progress -> [ "Running " ^ name ^ "…" ]
                       | `Queued -> [ "Waiting for a runner…" ]
                     in
                     (Wire.actions_log_to_json {
                         job_id = id;
                         lines = Derived.Foreign.taken (`List (List.map (fun line -> `String line) lines));
                       } :> Yojson.Safe.t))
                   (List.find_opt (fun (i, _, _, _) -> i = id) jobs))));
    };
    {
      name = "rerun_failed_jobs";
      about = "Rerun the failed jobs of a run.";
      access = Tool.Changes;
      fields = [ By_fields.required "run_id" `Integer "Run id" ];
      run =
        (fun arguments ->
          Result.bind (found arguments) (fun ((id, _, _, _, _, _, _, _) as found) ->
              match Hashtbl.find_opt run_states id with
              | Some `Failure ->
                  Hashtbl.replace run_states id `In_progress;
                  List.iter
                    (fun (job, owner, _, _) ->
                      match Hashtbl.find_opt job_states job with
                      | Some (`Failed_at _) when owner = id -> Hashtbl.replace job_states job `In_progress
                      | _ -> ())
                    jobs;
                  Ok (run found)
              | _ -> Error { Tool.code = "no_failed_jobs"; id = Tool.Numbered id; text = Printf.sprintf "Run %d has no failed jobs" id }));
    };
  ]

let docker { World.Docker.containers; states; images; logs; quiet } =
  let states = Hashtbl.of_seq (List.to_seq states) in
  let removed = Hashtbl.create 2 in
  let restarts = Hashtbl.create 4 in
  let ago text =
    let minutes =
      match String.split_on_char ' ' text with
      | [ n; unit; "ago" ] ->
          let n = Option.value ~default:1 (int_of_string_opt n) in
          if String.starts_with ~prefix:"minute" unit then n
          else if String.starts_with ~prefix:"hour" unit then n * 60
          else if String.starts_with ~prefix:"day" unit then n * 1440
          else if String.starts_with ~prefix:"week" unit then n * 10080
          else n * 43200
      | [ n; unit ] ->
          let n = Option.value ~default:1 (int_of_string_opt n) in
          if String.starts_with ~prefix:"minute" unit then n else if String.starts_with ~prefix:"hour" unit then n * 60 else n
      | [ "yesterday" ] -> 1440
      | _ -> 0
    in
    let total = (17 * 1440) + (9 * 60) + 41 - minutes in
    if total < 0 then "2026-10-18T09:41:00Z" else Printf.sprintf "2026-11-%02dT%02d:%02d:00Z" ((total / 1440) + 1) (total mod 1440 / 60) (total mod 60)
  in
  let bytes size =
    Scanf.sscanf_opt size "%d%s" (fun n unit -> match unit with "GB" -> n * 1_000_000_000 | "MB" -> n * 1_000_000 | "kB" -> n * 1000 | _ -> n) |> Option.value ~default:0
  in
  let image_record (id, repository, tag, size, created) : Wire.docker_image =
    let full = id ^ String.make (max 0 (71 - String.length id)) '0' in
    {
      id = full;
      tags = Derived.Foreign.of_json (list_to_json string_to_json [ repository ^ ":" ^ tag ]);
      short_id = String.sub full 0 (min (String.length full) 17);
      labels = Derived.Foreign.of_json (Derived.Empty.to_json Derived.Empty.Empty);
      repo_tags = Derived.Foreign.of_json (list_to_json string_to_json [ repository ^ ":" ^ tag ]);
      repo_digests = Derived.Foreign.of_json (list_to_json string_to_json []);
      created = ago created;
      size = bytes size;
    }
  in
  let image_json image = (Wire.docker_image_to_json (image_record image) :> Yojson.Safe.t) in
  let state id = Option.value ~default:(`Up "2 hours") (Hashtbl.find_opt states id) in
  let described (id, name, image, ports) : Wire.docker_container =
    let status, running, exit_code, started_at, finished_at =
      match state id with
      | `Up since -> ("running", true, 0, ago since, "0001-01-01T00:00:00Z")
      | `Exited (code, when_) -> ("exited", false, code, ago "2 hours", ago when_)
    in
    let bindings =
      List.filter_map
        (fun binding ->
          match String.split_on_char '>' binding with
          | [ host; inner ] -> (
              match String.split_on_char ':' (String.sub host 0 (String.length host - 1)) with
              | [ host_ip; host_port ] -> Some (inner, [ ({ host_ip; host_port } : Wire.docker_port) ])
              | _ -> None)
          | _ -> None)
        (List.filter (fun part -> part <> "") (String.split_on_char ',' (String.concat "" (String.split_on_char ' ' ports))))
    in
    {
      id = id ^ String.make 52 '0';
      name;
      short_id = id;
      image = Option.map image_record (List.find_opt (fun (_, repository, tag, _, _) -> repository ^ ":" ^ tag = image) images);
      status;
      labels = { com_docker_compose_service = name };
      ports = Keyed (if running then bindings else []);
      created = ago "2 hours";
      state = { status; running; exit_code; started_at; finished_at; error = "" };
      restart_count = Option.value ~default:0 (Hashtbl.find_opt restarts id);
      networks = [ "compose_default" ];
      mounts = [];
      config = { hostname = id; user = ""; image };
    }
  in
  let container found = (Wire.docker_container_to_json (described found) :> Yojson.Safe.t) in
  let present () = List.filter (fun (id, _, _, _) -> not (Hashtbl.mem removed id)) containers in
  let found arguments =
    Result.bind (By_fields.given arguments "container_id") (fun wanted ->
        Option.to_result ~none:(Tool.unknown "container" (`Named wanted))
          (List.find_opt (fun (id, name, _, _) -> id = wanted || name = wanted || String.starts_with ~prefix:id wanted) (present ())))
  in
  let id_field = By_fields.required "container_id" `String "Container ID or name" in
  [
    {
      By_fields.name = "list_containers";
      about = "List all Docker containers";
      access = Tool.Reads;
      fields = [ By_fields.optional "all" `Boolean "Show all containers (default shows just running)"; By_fields.optional "filters" `Object "Filter containers" ];
      run =
        (fun arguments ->
          let shown =
            List.filter
              (fun (id, _, _, _) -> By_fields.flag arguments "all" ~set:true ~unset:(match state id with `Up _ -> true | `Exited _ -> false))
              (present ())
          in
          Ok (Wire.docker_result_to_json {
              result = Derived.Foreign.taken (`List (List.map container shown));
            } :> Yojson.Safe.t));
    };
    {
      name = "list_images";
      about = "List Docker images";
      access = Tool.Reads;
      fields = [ By_fields.optional "name" `String "Filter images by repository name"; By_fields.optional "all" `Boolean "Show all images (default hides intermediate)" ];
      run =
        (fun arguments ->
          let keeps (_, repository, _, _, _) = Option.fold ~none:true ~some:(fun wanted -> mentions repository wanted) (By_fields.text arguments "name") in
          Ok (Wire.docker_result_to_json {
              result = Derived.Foreign.taken (`List (List.map image_json (List.filter keeps images)));
            } :> Yojson.Safe.t));
    };
    {
      name = "fetch_container_logs";
      about = "Fetch logs for a Docker container";
      access = Tool.Reads;
      fields = [ id_field; By_fields.optional "tail" `Integer "Number of lines to show from the end" ];
      run =
        (fun arguments ->
          Result.map
            (fun (_, name, _, _) ->
              let lines = Option.value ~default:quiet (List.assoc_opt name logs) in
              let tail = By_fields.number arguments "tail" ~default:100 in
              (Wire.docker_logs_to_json {
                  logs = Derived.Foreign.taken (`List (List.map (fun line -> `String line) (List.filteri (fun i _ -> i >= List.length lines - tail) lines)));
                } :> Yojson.Safe.t))
            (found arguments));
    };
    {
      name = "start_container";
      about = "Start a Docker container";
      access = Tool.Changes;
      fields = [ id_field ];
      run =
        (fun arguments ->
          Result.map
            (fun ((id, _, _, _) as found) ->
              Hashtbl.replace states id (`Up "0 minutes");
              Hashtbl.replace restarts id (1 + Option.value ~default:0 (Hashtbl.find_opt restarts id));
              container found)
            (found arguments));
    };
    {
      name = "stop_container";
      about = "Stop a Docker container";
      access = Tool.Changes;
      fields = [ id_field ];
      run =
        (fun arguments ->
          Result.map
            (fun ((id, _, _, _) as found) ->
              Hashtbl.replace states id (`Exited (0, "0 minutes ago"));
              container found)
            (found arguments));
    };
    {
      name = "remove_container";
      about = "Remove a Docker container";
      access = Tool.Changes;
      fields = [ id_field; By_fields.optional "force" `Boolean "Force remove the container" ];
      run =
        (fun arguments ->
          Result.bind (found arguments) (fun ((id, name, _, _) as found) ->
              match (state id, By_fields.flag arguments "force" ~set:`Force ~unset:`Gentle) with
              | `Up _, `Gentle -> Error { Tool.code = "container_running"; id = Tool.Named name; text = "Stop the container before removing it, or force the removal" }
              | `Exited _, _ | `Up _, `Force ->
                  let last = described found in
                  Hashtbl.replace removed id ();
                  Ok (Wire.docker_container_to_json { last with status = "removed" } :> Yojson.Safe.t)));
    };
  ]

let servers (world : World.t) : (string * (unit -> Tool.t list)) list =
  [
    ("vercel", fun () -> vercel world.World.vercel);
    ("pagerduty", fun () -> List.map By_fields.tool (Demo_pagerduty.tools world.World.pagerduty));
    ("grafana", fun () -> List.map By_fields.tool (Demo_grafana.tools world.World.grafana));
    ("kubernetes", fun () -> List.map By_fields.tool (kubernetes world.World.kubernetes));
    ("postgres", fun () -> List.map By_fields.tool (postgres world.World.postgres));
    ("stripe", fun () -> List.map By_fields.tool (Demo_stripe.tools world.World.stripe));
    ("aws", fun () -> List.map By_fields.tool (aws world.World.aws));
    ("cloudflare", fun () -> List.map By_fields.tool (cloudflare world.World.cloudflare));
    ("actions", fun () -> List.map By_fields.tool (actions world.World.actions));
    ("docker", fun () -> List.map By_fields.tool (docker world.World.docker));
  ]
