open Jsonkit.Primitives

type t = { title : string; count : string; rows : Page.Row.t list } [@@deriving to_json]
type error = Failed of { tool : string; said : string } | Unreadable of string

open Lwt_result.Syntax

let asked call tool (arguments : Yojson.Basic.t) read =
  Lwt.map
    (function
      | Error said -> Error (`First (Failed { tool; said }))
      | Ok answer -> Result.map_error (fun (`Derived _) -> `First (Unreadable tool)) (Derived.read read answer))
    (call tool (arguments :> Yojson.Safe.t))

let nothing = Yojson.Safe.to_basic Derived.no_fields
let counted n one many = string_of_int n ^ " " ^ match n with 1 -> one | _ -> many
let row ?under ?(right = Page.Row.Bare) tone title : Page.Row.t = { tone; title; under; right }
let joined parts = match List.filter (fun part -> part <> "") parts with [] -> None | kept -> Some (String.concat " · " kept)
let first_of = function [] -> None | first :: _ -> Some first

(** Sentry's hosted server (mcp.sentry.dev): the organisation, then its unresolved issues. *)
module Sentry = struct
  type organization = { slug : string } [@@deriving of_json]
  type organizations = { organizations : organization list } [@@deriving of_json]
  type searched = { organization_slug : string; [@key "organizationSlug"] query : string; limit : int } [@@deriving to_json]

  type issue = {
    short_id : string; [@key "shortId"]
    title : string;
    culprit : string option; [@option]
    occurrences : int; [@default 0]
    substatus : string option; [@option]
  }
  [@@deriving of_json]

  type issues = { issues : issue list } [@@deriving of_json]
end

(** Linear's server (mcp.linear.app): the issues assigned to the person, those not done. *)
module Linear = struct
  type listed = { assignee : string; limit : int } [@@deriving to_json]
  type priority = { name : string } [@@deriving of_json]

  type issue = {
    identifier : string;
    title : string;
    status : string;
    status_type : string; [@key "statusType"]
    priority : priority option; [@option]
  }
  [@@deriving of_json]

  type issues = { issues : issue list } [@@deriving of_json]
end

(** Datadog's server (mcp.datadoghq.com): the monitors in alert. *)
module Datadog = struct
  type searched = { query : string } [@@deriving to_json]
  type monitor = { name : string; status : string; tags : string list [@default []] } [@@deriving of_json]
  type monitors = { monitors : monitor list } [@@deriving of_json]
end

(** Grafana's server (mcp-grafana): the alert rules that fire. *)
module Grafana = struct
  type listed = { operation : string; states : string list } [@@deriving to_json]

  type rule = { title : string; state : string; rule_group : string; [@default ""] for_ : string [@key "for"] [@default ""] }
  [@@deriving of_json]

  type rules = { rules : rule list } [@@deriving of_json]
end

(** Notion's server (mcp.notion.com): the pages edited last. *)
module Notion = struct
  type searched = { query : string; page_size : int } [@@deriving to_json]
  type result = { title : string; type_ : string; [@key "type"] timestamp : string [@default ""] } [@@deriving of_json]
  type results = { results : result list } [@@deriving of_json]
end

(** Stripe's server (mcp.stripe.com): the account, then its payments that failed. *)
module Stripe = struct
  type account = { stripe_context : string; livemode : bool [@default false] } [@@deriving of_json]
  type accounts = { accounts : account list } [@@deriving of_json]
  type limited = { limit : int } [@@deriving to_json]

  type read = { stripe_api_operation_id : string; parameters : limited; stripe_context : string; livemode : bool } [@@deriving to_json]

  type failure = { message : string [@default ""]; code : string [@default ""] } [@@deriving of_json]

  type intent = {
    amount : int;
    currency : string;
    description : string; [@default ""]
    customer : string option; [@option]
    last_payment_error : failure option; [@option]
  }
  [@@deriving of_json]

  type intents = { data : intent list } [@@deriving of_json]
end

(** GitLab's server (gitlab.com/api/v4/mcp): the first project's open merge requests. *)
module Gitlab = struct
  type project = { full_path : string [@key "fullPath"] } [@@deriving of_json]
  type projects = { nodes : project list } [@@deriving of_json]
  type listed = { project_id : string; state : string } [@@deriving to_json]
  type person = { username : string } [@@deriving of_json]

  type request = {
    iid : string;
    title : string;
    draft : bool; [@default false]
    author : person;
    target_branch : string; [@key "targetBranch"] [@default ""]
    detailed_merge_status : string; [@key "detailedMergeStatus"] [@default ""]
  }
  [@@deriving of_json]

  type requests = { nodes : request list } [@@deriving of_json]
end

(** Atlassian's Rovo server (mcp.atlassian.com): the first site, then the person's Jira issues not done. *)
module Atlassian = struct
  type site = { id : string } [@@deriving of_json]
  type sites = site list [@@deriving of_json]

  type searched = { cloud_id : string; [@key "cloudId"] jql : string; max_results : int; [@key "maxResults"] fields : string list }
  [@@deriving to_json]

  type category = { key : string } [@@deriving of_json]
  type status = { name : string; status_category : category [@key "statusCategory"] } [@@deriving of_json]
  type named = { name : string } [@@deriving of_json]

  type fields = {
    summary : string;
    status : status;
    priority : named option; [@option]
    issuetype : named option; [@option]
  }
  [@@deriving of_json]

  type issue = { key : string; fields : fields } [@@deriving of_json]
  type issues = { issues : issue list } [@@deriving of_json]
end

(** The Kubernetes server of the containers project: every pod, those not running first. *)
module Kubernetes = struct
  type listed = { api_version : string; [@key "apiVersion"] kind : string } [@@deriving to_json]

  type pod = {
    name : string; [@key "Name"]
    namespace : string; [@key "Namespace"] [@default ""]
    ready : string; [@key "Ready"] [@default ""]
    status : string; [@key "Status"]
    restarts : string; [@key "Restarts"] [@default ""]
  }
  [@@deriving of_json]

  type pods = pod list [@@deriving of_json]
  type listing = { items : pods } [@@deriving of_json]
end

(** Google's MCP Toolbox for Postgres: the tables, with their sizes when it tells them. *)
module Postgres = struct
  type listed = { output_format : string } [@@deriving to_json]
  type table = { schema_name : string; object_name : string } [@@deriving of_json]
  type tables = table list [@@deriving of_json]
  type stat = { table_name : string; live_rows : int; [@default 0] total_size_bytes : int [@default 0] } [@@deriving of_json]
  type stats = stat list [@@deriving of_json]
  type asked = { limit : int } [@@deriving to_json]
end

let integrations = [ "sentry"; "linear"; "datadog"; "grafana"; "notion"; "stripe"; "gitlab"; "atlassian"; "kubernetes"; "postgres" ]

let screen ~integration ~call =
  match integration with
  | "sentry" ->
      Some
        (let* { organizations } = asked call "find_organizations" nothing Sentry.organizations_of_json in
         match first_of organizations with
         | None -> Lwt.return_ok { title = "Unresolved issues"; count = "0 open"; rows = [] }
         | Some { slug } ->
             let* { issues } =
               asked call "search_issues" (Sentry.searched_to_json { organization_slug = slug; query = "is:unresolved"; limit = 8 }) Sentry.issues_of_json
             in
             Lwt.return_ok
               {
                 title = "Unresolved issues";
                 count = counted (List.length issues) "open" "open";
                 rows =
                   List.map
                     (fun (issue : Sentry.issue) ->
                       row Red issue.title
                         ?under:(joined [ issue.short_id; Option.value ~default:"" issue.culprit; counted issue.occurrences "event" "events" ])
                         ~right:(Pill (match issue.substatus with Some "new" -> "New" | Some "regressed" -> "Regressed" | Some _ | None -> "Unresolved")))
                     issues;
               })
  | "linear" ->
      Some
        (let* { issues } = asked call "list_issues" (Linear.listed_to_json { assignee = "me"; limit = 25 }) Linear.issues_of_json in
         let open_ = List.filter (fun (issue : Linear.issue) -> not (List.mem issue.status_type [ "completed"; "canceled" ])) issues in
         Lwt.return_ok
           {
             title = "My issues";
             count = counted (List.length open_) "open" "open";
             rows =
               List.map
                 (fun (issue : Linear.issue) ->
                   row
                     (match issue.status_type with "started" -> Blue | "unstarted" | "backlog" -> Gray | _ -> Purple)
                     issue.title
                     ?under:(joined [ issue.identifier; Option.fold ~none:"" ~some:(fun (priority : Linear.priority) -> priority.name) issue.priority ])
                     ~right:(Pill issue.status))
                 open_;
           })
  | "datadog" ->
      Some
        (let* { monitors } = asked call "search_datadog_monitors" (Datadog.searched_to_json { query = "status:alert" }) Datadog.monitors_of_json in
         Lwt.return_ok
           {
             title = "Monitors in alert";
             count = counted (List.length monitors) "alerting" "alerting";
             rows =
               List.map
                 (fun (monitor : Datadog.monitor) ->
                   row
                     (match monitor.status with "Alert" -> Red | "Warn" -> Purple | "OK" -> Green | _ -> Gray)
                     monitor.name ?under:(joined monitor.tags) ~right:(Pill monitor.status))
                 monitors;
           })
  | "grafana" ->
      Some
        (let* { rules } = asked call "alerting_rules_read" (Grafana.listed_to_json { operation = "list"; states = [ "firing" ] }) Grafana.rules_of_json in
         Lwt.return_ok
           {
             title = "Firing alerts";
             count = counted (List.length rules) "firing" "firing";
             rows =
               List.map
                 (fun (rule : Grafana.rule) ->
                   row (match rule.state with "firing" -> Red | "pending" -> Purple | _ -> Green) rule.title
                     ?under:(joined [ rule.rule_group; (match rule.for_ with "" -> "" | wait -> "for " ^ wait) ])
                     ~right:(Pill (String.capitalize_ascii rule.state)))
                 rules;
           })
  | "notion" ->
      Some
        (let* { results } = asked call "notion-search" (Notion.searched_to_json { query = ""; page_size = 8 }) Notion.results_of_json in
         Lwt.return_ok
           {
             title = "Recent pages";
             count = counted (List.length results) "page" "pages";
             rows =
               List.map
                 (fun (result : Notion.result) ->
                   row Gray result.title ?under:(joined [ String.capitalize_ascii result.type_; (match result.timestamp with "" -> "" | at -> "edited " ^ String.sub at 0 (min 10 (String.length at))) ]))
                 results;
           })
  | "stripe" ->
      Some
        (let* { accounts } = asked call "list_available_accounts_or_orgs" nothing Stripe.accounts_of_json in
         match first_of accounts with
         | None -> Lwt.return_ok { title = "Failed payments"; count = "0 failed"; rows = [] }
         | Some { stripe_context; livemode } ->
             let* { data } =
               asked call "stripe_api_read"
                 (Stripe.read_to_json { stripe_api_operation_id = "GetPaymentIntents"; parameters = { limit = 100 }; stripe_context; livemode })
                 Stripe.intents_of_json
             in
             let failed = List.filter_map (fun (intent : Stripe.intent) -> Option.map (fun failure -> (intent, failure)) intent.last_payment_error) data in
             Lwt.return_ok
               {
                 title = "Failed payments";
                 count = counted (List.length failed) "failed" "failed";
                 rows =
                   List.map
                     (fun ((intent : Stripe.intent), (failure : Stripe.failure)) ->
                       let amount = Printf.sprintf "%d.%02d %s" (intent.amount / 100) (intent.amount mod 100) (String.uppercase_ascii intent.currency) in
                       row Red
                         (Option.value ~default:amount (joined [ amount; intent.description ]))
                         ?under:(joined [ Option.value ~default:"" intent.customer; (match failure.message with "" -> failure.code | said -> said) ])
                         ~right:(Pill "Failed"))
                     failed;
               })
  | "gitlab" ->
      Some
        (let* ({ nodes = projects } : Gitlab.projects) = asked call "list_projects" nothing Gitlab.projects_of_json in
         match first_of projects with
         | None -> Lwt.return_ok { title = "Merge requests"; count = "0 open"; rows = [] }
         | Some { full_path } ->
             let* ({ nodes = merge_requests } : Gitlab.requests) =
               asked call "list_merge_requests" (Gitlab.listed_to_json { project_id = full_path; state = "opened" }) Gitlab.requests_of_json
             in
             Lwt.return_ok
               {
                 title = "Merge requests · " ^ full_path;
                 count = counted (List.length merge_requests) "open" "open";
                 rows =
                   List.map
                     (fun (request : Gitlab.request) ->
                       let tone, word =
                         match (request.draft, request.detailed_merge_status) with
                         | true, _ -> (Page.Tone.Gray, "Draft")
                         | false, "ci_still_running" -> (Blue, "Running")
                         | false, "ci_must_pass" -> (Red, "Failed")
                         | false, "mergeable" -> (Green, "Ready")
                         | false, _ -> (Purple, "Review")
                       in
                       row tone request.title ?under:(joined [ "!" ^ request.iid; request.author.username; request.target_branch ]) ~right:(Pill word))
                     merge_requests;
               })
  | "atlassian" ->
      Some
        (let* sites = asked call "getAccessibleAtlassianResources" nothing Atlassian.sites_of_json in
         match first_of sites with
         | None -> Lwt.return_ok { title = "My open issues"; count = "0 open"; rows = [] }
         | Some { id } ->
             let* { issues } =
               asked call "searchJiraIssuesUsingJql"
                 (Atlassian.searched_to_json
                    {
                      cloud_id = id;
                      jql = "assignee = currentUser() AND statusCategory != Done ORDER BY updated DESC";
                      max_results = 10;
                      fields = [ "summary"; "status"; "priority"; "issuetype" ];
                    })
                 Atlassian.issues_of_json
             in
             let name = Option.fold ~none:"" ~some:(fun (named : Atlassian.named) -> named.name) in
             Lwt.return_ok
               {
                 title = "My open issues";
                 count = counted (List.length issues) "open" "open";
                 rows =
                   List.map
                     (fun (issue : Atlassian.issue) ->
                       row
                         (match issue.fields.status.status_category.key with "indeterminate" -> Blue | "done" -> Green | _ -> Gray)
                         issue.fields.summary
                         ?under:(joined [ issue.key; name issue.fields.issuetype; name issue.fields.priority ])
                         ~right:(Pill issue.fields.status.name))
                     issues;
               })
  | "kubernetes" ->
      Some
        (let* listed = asked call "resources_list" (Kubernetes.listed_to_json { api_version = "v1"; kind = "Pod" }) Derived.Foreign.of_json in
         let* pods =
           Lwt.return
             (Option.to_result ~none:(`First (Unreadable "resources_list"))
                (List.find_map
                   (fun reader -> Result.to_option (Derived.Foreign.read reader listed))
                   [
                     (fun json -> (Kubernetes.listing_of_json json).items);
                     Kubernetes.pods_of_json;
                     (fun json -> match string_of_json json with _said -> []);
                   ]))
         in
         let running (pod : Kubernetes.pod) = pod.status = "Running" && not (String.starts_with ~prefix:"0/" pod.ready) in
         let failing, fine = List.partition (fun pod -> not (running pod)) pods in
         Lwt.return_ok
           {
             title = "Pods";
             count = counted (List.length failing) "not running" "not running";
             rows =
               List.map
                 (fun (pod : Kubernetes.pod) ->
                   row
                     (match pod.status with "Running" when running pod -> Green | "Pending" | "ContainerCreating" -> Purple | "Completed" | "Succeeded" -> Gray | _ -> Red)
                     pod.name
                     ?under:(joined [ pod.namespace; pod.ready; (match pod.restarts with "" | "0" -> "" | restarts -> restarts ^ " restarts") ])
                     ~right:(Pill pod.status))
                 (failing @ fine);
           })
  | "postgres" ->
      Some
        (let* tables = asked call "list_tables" (Postgres.listed_to_json { output_format = "simple" }) Postgres.tables_of_json in
         Lwt.bind (asked call "list_table_stats" (Postgres.asked_to_json { limit = 100 }) Postgres.stats_of_json) (fun stats ->
             let stats = Result.value ~default:[] stats in
             Lwt.return_ok
               {
                 title = "Tables";
                 count = counted (List.length tables) "table" "tables";
                 rows =
                   List.map
                     (fun (table : Postgres.table) ->
                       row Gray
                         (table.schema_name ^ "." ^ table.object_name)
                         ?under:
                           (Option.map
                              (fun (stat : Postgres.stat) -> counted stat.live_rows "row" "rows" ^ " · " ^ string_of_int ((stat.total_size_bytes + 1023) / 1024) ^ " kB")
                              (List.find_opt (fun (stat : Postgres.stat) -> stat.table_name = table.object_name) stats)))
                     tables;
               }))
  | _ -> None

let explained = function
  | Failed { tool; said } -> "Its " ^ tool ^ " failed: " ^ said
  | Unreadable tool -> "Its " ^ tool ^ " answered in a shape TeaIDE cannot read."
