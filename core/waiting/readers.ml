open Jsonkit.Primitives

type call = integration:string -> tool:string -> Yojson.Safe.t -> (Yojson.Safe.t, string) result Lwt.t

let integration : Protocol.waiting_source -> string = function
  | From_sentry -> "sentry"
  | From_github -> "github"
  | From_linear -> "linear"
  | From_datadog -> "datadog"
  | From_stripe -> "stripe"
  | From_grafana -> "grafana"

let title : Protocol.waiting_source -> string = function
  | From_sentry -> "Sentry"
  | From_github -> "GitHub"
  | From_linear -> "Linear"
  | From_datadog -> "Datadog"
  | From_stripe -> "Stripe"
  | From_grafana -> "Grafana"

let words : Protocol.waiting_kind -> string = function
  | New_sentry_issue | Checks_failed | Monitor_alerting | Payment_failed | Alert_firing -> "Fix this."
  | Review_requested -> "Review this."
  | Mentioned | Assigned_on_github | Assigned_on_linear -> "Look into this."

let source_of : Protocol.waiting_kind -> Protocol.waiting_source = function
  | New_sentry_issue -> From_sentry
  | Review_requested | Checks_failed | Mentioned | Assigned_on_github -> From_github
  | Assigned_on_linear -> From_linear
  | Monitor_alerting -> From_datadog
  | Payment_failed -> From_stripe
  | Alert_firing -> From_grafana

let item ~kind ~key ~scope ~title ~meta ~at ~link : Protocol.waiting_item =
  let source = source_of kind in
  {
    key = integration source ^ ":" ^ key;
    kind;
    source;
    scope;
    title;
    meta;
    at = Option.fold ~none:"" ~some:Clock.to_rfc3339 (Option.bind at Clock.of_rfc3339);
    link;
    detail = [];
  }

module Wire = struct
  type sentry_search = {
    organization_slug : string; [@key "organizationSlug"]
    region_url : string option; [@key "regionUrl"] [@option] [@drop_default]
    query : string;
    sort : string;
    limit : int;
  }
  [@@deriving to_json]

  type sentry_issue_ask = { organization_slug : string; [@key "organizationSlug"] issue_id : string [@key "issueId"] } [@@deriving to_json]
  type github_notifications = { filter : string } [@@deriving to_json]

  type github_logs = { owner : string; repo : string; run_id : int; failed_only : bool; return_content : bool; tail_lines : int }
  [@@deriving to_json]

  type github_pull = { owner : string; repo : string; method_ : string; [@key "method"] pull_number : int [@key "pullNumber"] } [@@deriving to_json]
  type github_issue = { owner : string; repo : string; method_ : string; [@key "method"] issue_number : int } [@@deriving to_json]
  type linear_issues = { assignee : string; limit : int } [@@deriving to_json]
  type datadog_monitors = { query : string } [@@deriving to_json]

  type stripe_read = {
    stripe_context : string;
    livemode : bool;
    stripe_api_operation_id : string;
    parameters : stripe_limit;
  }
  [@@deriving to_json]

  and stripe_limit = { limit : int } [@@deriving to_json]

  type grafana_rules = { operation : string; states : string list } [@@deriving to_json]

  module Read = struct
    open Derived.Lenient

    type sentry_org = { slug : string; region_url : string option [@key "regionUrl"] [@option] } [@@deriving of_json]
    type sentry_orgs = { organizations : sentry_org list } [@@deriving of_json]

    type sentry_issue = {
      short_id : string; [@key "shortId"]
      title : string;
      url : string option; [@option]
      occurrences : int option; [@option]
      users_impacted : int option; [@key "usersImpacted"] [@option]
      first_seen : string option; [@key "firstSeen"] [@option]
      last_seen : string option; [@key "lastSeen"] [@option]
      project_slug : string option; [@key "projectSlug"] [@option]
    }
    [@@deriving of_json]

    type sentry_issues = { issues : sentry_issue list } [@@deriving of_json]

    type sentry_frame = {
      filename : string option; [@option]
      function_ : string option; [@key "function"] [@option]
      line_no : int option; [@key "lineNo"] [@option]
      in_app : bool option; [@key "inApp"] [@option]
    }
    [@@deriving of_json]

    type sentry_stack = { frames : sentry_frame list option [@option] } [@@deriving of_json]

    type sentry_exception = { type_ : string option; [@key "type"] [@option] value : string option; [@option] stacktrace : sentry_stack option [@option] }
    [@@deriving of_json]

    type sentry_event = { exceptions : sentry_exception list option [@option] } [@@deriving of_json]
    type sentry_details = { event : sentry_event option [@option] } [@@deriving of_json]
    type github_repository = { full_name : string } [@@deriving of_json]
    type github_subject = { title : string; type_ : string; [@key "type"] url : string option [@option] } [@@deriving of_json]

    type github_notification = {
      id : string;
      repository : github_repository option; [@option]
      subject : github_subject;
      reason : string;
      updated_at : string option; [@option]
    }
    [@@deriving of_json]

    type github_notifications = github_notification list [@@deriving of_json]
    type github_log = { job_name : string option; [@option] logs_content : string option [@option] } [@@deriving of_json]
    type github_logs = { logs : github_log list option [@option] } [@@deriving of_json]
    type github_text = { body : string option [@option] } [@@deriving of_json]
    type linear_priority = { name : string } [@@deriving of_json]

    type linear_issue = {
      identifier : string;
      title : string;
      description : string option; [@option]
      url : string option; [@option]
      priority : linear_priority option; [@option]
      status : string option; [@option]
      status_type : string option; [@key "statusType"] [@option]
      team : string option; [@option]
      updated_at : string option; [@key "updatedAt"] [@option]
    }
    [@@deriving of_json]

    type linear_issues = { issues : linear_issue list } [@@deriving of_json]

    type datadog_monitor = {
      id : int;
      name : string;
      status : string option; [@option]
      message : string option; [@option]
      query : string option; [@option]
      priority : int option; [@option]
      tags : string list option; [@option]
      last_triggered : string option; [@option]
      url : string option; [@option]
    }
    [@@deriving of_json]

    type datadog_monitors = { monitors : datadog_monitor list } [@@deriving of_json]
    type stripe_account = { stripe_context : string; livemode : bool option; [@option] name : string option [@option] } [@@deriving of_json]
    type stripe_accounts = { accounts : stripe_account list } [@@deriving of_json]

    type stripe_error = { code : string option; [@option] message : string option; [@option] decline_code : string option [@option] }
    [@@deriving of_json]

    type stripe_intent = {
      id : string;
      amount : int option; [@option]
      currency : string option; [@option]
      created : int option; [@option]
      customer : string option; [@option]
      description : string option; [@option]
      status : string option; [@option]
      last_payment_error : stripe_error option; [@option]
    }
    [@@deriving of_json]

    type stripe_intents = { data : stripe_intent list } [@@deriving of_json]

    type grafana_rule = {
      uid : string;
      title : string;
      rule_group : string option; [@option]
      last_evaluation : string option; [@option]
      labels : string Derived.Keyed.t option; [@option]
      annotations : string Derived.Keyed.t option; [@option]
    }
    [@@deriving of_json]

    type grafana_rules = { rules : grafana_rule list } [@@deriving of_json]
  end
end

let ( let** ) = Lwt_result.bind

let asked (call : call) source ~tool reader arguments =
  Lwt.map
    (fun answer ->
      Result.bind answer (fun json ->
          Result.map_error (fun (`Derived _) -> integration source ^ "." ^ tool ^ " answered in another shape") (Derived.read reader json)))
    (call ~integration:(integration source) ~tool arguments)

let clipped room text = match String.length text > room with true -> String.sub text 0 (room - 1) ^ "…" | false -> text
let lines ?(most = 20) text = List.filteri (fun index _ -> index < most) (List.filter (fun line -> String.trim line <> "") (String.split_on_char '\n' text))
let plural count one many = Printf.sprintf "%d %s" count (if count = 1 then one else many)
let clock_of text = Option.fold ~none:"" ~some:(fun at -> String.sub (Clock.to_rfc3339 at) 11 5) (Clock.of_rfc3339 text)

let sentry_org call =
  asked call From_sentry ~tool:"find_organizations" Wire.Read.sentry_orgs_of_json Derived.no_fields
  |> Lwt_result.map (fun (found : Wire.Read.sentry_orgs) -> List.nth_opt found.organizations 0)

let github_place link =
  let prefix = "https://api.github.com/repos/" in
  match String.starts_with ~prefix link with
  | false -> None
  | true -> (
      match String.split_on_char '/' (String.sub link (String.length prefix) (String.length link - String.length prefix)) with
      | owner :: repo :: rest -> Some (owner, repo, rest)
      | _ -> None)

let read call (source : Protocol.waiting_source) =
  match source with
  | From_sentry ->
      let** org = sentry_org call in
      Option.fold ~none:(Lwt.return_ok [])
        ~some:(fun (org : Wire.Read.sentry_org) ->
          Lwt_result.map
            (fun (found : Wire.Read.sentry_issues) ->
              List.map
                (fun (issue : Wire.Read.sentry_issue) ->
                  item ~kind:New_sentry_issue ~key:issue.short_id
                    ~scope:(Option.value ~default:org.slug issue.project_slug)
                    ~title:issue.title
                    ~meta:
                      (String.concat " · "
                         (List.filter_map Fun.id
                            [
                              Option.map (fun count -> plural count "event" "events") issue.occurrences;
                              Option.map (fun count -> plural count "user" "users") issue.users_impacted;
                              Option.map (fun first -> "first seen " ^ clock_of first) issue.first_seen;
                            ]))
                    ~at:issue.last_seen ~link:(Option.value ~default:"" issue.url))
                found.issues)
            (asked call From_sentry ~tool:"search_issues" Wire.Read.sentry_issues_of_json
               (Wire.sentry_search_to_json { organization_slug = org.slug; region_url = org.region_url; query = "is:unresolved is:new"; sort = "date"; limit = 10 }
                 :> Yojson.Safe.t)))
        org
  | From_github ->
      Lwt_result.map
        (List.filter_map (fun (note : Wire.Read.github_notification) ->
             let number = Option.bind (Option.bind note.subject.url github_place) (fun (_, _, rest) -> Option.bind (List.nth_opt (List.rev rest) 0) int_of_string_opt) in
             let thing = match note.subject.type_ with "PullRequest" -> "pull request" | "Issue" -> "issue" | "CheckSuite" -> "workflow run" | other -> String.lowercase_ascii other in
             let numbered = Option.fold ~none:thing ~some:(fun number -> Printf.sprintf "%s #%d" thing number) number in
             let kind : (Protocol.waiting_kind * string) option =
               match note.reason with
               | "review_requested" -> Some (Review_requested, "Your review is requested · " ^ numbered)
               | "ci_activity" -> Some (Checks_failed, "GitHub Actions · " ^ numbered)
               | "mention" | "team_mention" -> Some (Mentioned, "You were mentioned · " ^ numbered)
               | "assign" -> Some (Assigned_on_github, "Assigned to you · " ^ numbered)
               | _ -> None
             in
             Option.map
               (fun (kind, meta) ->
                 let link =
                   Option.fold ~none:""
                     ~some:(fun (owner, repo, rest) ->
                       String.concat "/" ([ "https://github.com"; owner; repo ] @ List.map (function "pulls" -> "pull" | part -> part) rest))
                     (Option.bind note.subject.url github_place)
                 in
                 item ~kind ~key:note.id ~scope:(Option.fold ~none:"" ~some:(fun (found : Wire.Read.github_repository) -> found.full_name) note.repository)
                   ~title:note.subject.title ~meta ~at:note.updated_at ~link)
               kind))
        (asked call From_github ~tool:"list_notifications" Wire.Read.github_notifications_of_json (Wire.github_notifications_to_json { filter = "default" } :> Yojson.Safe.t))
  | From_linear ->
      Lwt_result.map
        (fun (found : Wire.Read.linear_issues) ->
          List.filter_map
            (fun (issue : Wire.Read.linear_issue) ->
              match issue.status_type with
              | Some ("started" | "unstarted") ->
                  Some
                    { (item ~kind:Assigned_on_linear ~key:issue.identifier ~scope:(Option.value ~default:"" issue.team) ~title:(issue.identifier ^ " " ^ issue.title)
                       ~meta:
                         (String.concat " · "
                            (List.filter_map Fun.id
                               [ Some "Assigned to you"; Option.map (fun (priority : Wire.Read.linear_priority) -> "Priority: " ^ priority.name) issue.priority; issue.status ]))
                       ~at:issue.updated_at ~link:(Option.value ~default:"" issue.url))
                      with detail = lines (Option.value ~default:"" issue.description) }
              | Some _ | None -> None)
            found.issues)
        (asked call From_linear ~tool:"list_issues" Wire.Read.linear_issues_of_json (Wire.linear_issues_to_json { assignee = "me"; limit = 25 } :> Yojson.Safe.t))
  | From_datadog ->
      Lwt_result.map
        (fun (found : Wire.Read.datadog_monitors) ->
          List.filter_map
            (fun (monitor : Wire.Read.datadog_monitor) ->
              let tagged prefix =
                List.find_map
                  (fun tag -> match String.starts_with ~prefix tag with true -> Some (String.sub tag (String.length prefix) (String.length tag - String.length prefix)) | false -> None)
                  (Option.value ~default:[] monitor.tags)
              in
              match monitor.status with
              | Some "Alert" ->
                  Some
                    { (item ~kind:Monitor_alerting ~key:(string_of_int monitor.id) ~scope:(Option.value ~default:"Datadog" (tagged "service:"))
                       ~title:("Monitor “" ^ monitor.name ^ "” triggered")
                       ~meta:
                         (String.concat " · "
                            (List.filter_map Fun.id [ Option.map (fun priority -> "P" ^ string_of_int priority) monitor.priority; tagged "env:"; Option.map (fun _ -> "alerting") monitor.status ]))
                       ~at:monitor.last_triggered ~link:(Option.value ~default:"" monitor.url))
                      with detail = lines (Option.value ~default:"" monitor.message) @ Option.fold ~none:[] ~some:(fun query -> [ "Query: " ^ query ]) monitor.query }
              | Some _ | None -> None)
            found.monitors)
        (asked call From_datadog ~tool:"search_datadog_monitors" Wire.Read.datadog_monitors_of_json (Wire.datadog_monitors_to_json { query = "status:alert" } :> Yojson.Safe.t))
  | From_stripe ->
      let** accounts = asked call From_stripe ~tool:"list_available_accounts_or_orgs" Wire.Read.stripe_accounts_of_json Derived.no_fields in
      Option.fold ~none:(Lwt.return_ok [])
        ~some:(fun (account : Wire.Read.stripe_account) ->
          let live = Option.value ~default:false account.livemode in
          Lwt_result.map
            (fun (found : Wire.Read.stripe_intents) ->
              List.filter_map
                (fun (intent : Wire.Read.stripe_intent) ->
                  match (intent.status, intent.last_payment_error) with
                  | Some "requires_payment_method", Some failure ->
                      let reason = String.map (fun c -> if c = '_' then ' ' else c) (Option.value ~default:"declined" (Option.fold ~none:failure.code ~some:Option.some failure.decline_code)) in
                      Some
                        { (item ~kind:Payment_failed ~key:intent.id
                           ~scope:(Option.value ~default:"Stripe" account.name ^ if live then "" else " · test mode")
                           ~title:("Payment failed: " ^ reason)
                           ~meta:
                             (String.concat " · "
                                (List.filter_map Fun.id
                                   [
                                     Option.map
                                       (fun amount ->
                                         Printf.sprintf "%s%d.%02d" (match intent.currency with Some "usd" | None -> "$" | Some other -> String.uppercase_ascii other ^ " ") (amount / 100) (amount mod 100))
                                       intent.amount;
                                     intent.description;
                                   ]))
                           ~at:(Option.map (fun seconds -> Clock.to_rfc3339 (Clock.of_seconds (float_of_int seconds))) intent.created)
                           ~link:(Printf.sprintf "https://dashboard.stripe.com/%spayments/%s" (if live then "" else "test/") intent.id))
                          with detail = List.filter_map Fun.id [ failure.message; Option.map (fun customer -> "Customer: " ^ customer) intent.customer ] }
                  | _ -> None)
                found.data)
            (asked call From_stripe ~tool:"stripe_api_read" Wire.Read.stripe_intents_of_json
               (Wire.stripe_read_to_json { stripe_context = account.stripe_context; livemode = live; stripe_api_operation_id = "GetPaymentIntents"; parameters = { limit = 25 } }
                 :> Yojson.Safe.t)))
        (List.nth_opt accounts.accounts 0)
  | From_grafana ->
      Lwt_result.map
        (fun (found : Wire.Read.grafana_rules) ->
          List.map
            (fun (rule : Wire.Read.grafana_rule) ->
              let named key keyed = Option.bind keyed (fun (Derived.Keyed.Keyed pairs) -> List.assoc_opt key pairs) in
              { (item ~kind:Alert_firing ~key:rule.uid
                ~scope:(Option.value ~default:(Option.value ~default:"Grafana" rule.rule_group) (named "service" rule.labels))
                ~title:("Alert “" ^ rule.title ^ "” firing")
                ~meta:(String.concat " · " (List.filter_map Fun.id [ named "severity" rule.labels; named "summary" rule.annotations ]))
                ~at:rule.last_evaluation ~link:"")
                with detail = List.map (fun (key, value) -> key ^ ": " ^ value) (Option.fold ~none:[] ~some:(fun (Derived.Keyed.Keyed pairs) -> pairs) rule.annotations @ Option.fold ~none:[] ~some:(fun (Derived.Keyed.Keyed pairs) -> pairs) rule.labels) })
            found.rules)
        (asked call From_grafana ~tool:"alerting_rules_read" Wire.Read.grafana_rules_of_json (Wire.grafana_rules_to_json { operation = "list"; states = [ "firing" ] } :> Yojson.Safe.t))

let detailed call (waiting : Protocol.waiting_item) =
  let id = match String.index_opt waiting.key ':' with Some colon -> String.sub waiting.key (colon + 1) (String.length waiting.key - colon - 1) | None -> waiting.key in
  let on_github () =
    match String.split_on_char '/' waiting.link with
    | "https:" :: "" :: "github.com" :: owner :: repo :: rest -> Option.map (fun number -> (owner, repo, number)) (Option.bind (List.nth_opt (List.rev rest) 0) int_of_string_opt)
    | _ -> None
  in
  let found : (string list, string) result Lwt.t =
    match waiting.kind with
    | New_sentry_issue ->
        let** org = sentry_org call in
        Option.fold ~none:(Lwt.return_ok [])
          ~some:(fun (org : Wire.Read.sentry_org) ->
            Lwt_result.map
              (fun (found : Wire.Read.sentry_details) ->
                List.concat_map
                  (fun (raised : Wire.Read.sentry_exception) ->
                    String.concat ": " (List.filter_map Fun.id [ raised.type_; raised.value ])
                    :: List.rev_map
                         (fun (frame : Wire.Read.sentry_frame) ->
                           Printf.sprintf "%s:%s %s" (Option.value ~default:"?" frame.filename) (Option.fold ~none:"?" ~some:string_of_int frame.line_no) (Option.value ~default:"" frame.function_))
                         (List.filter
                            (fun (frame : Wire.Read.sentry_frame) -> frame.in_app = Some true)
                            (Option.value ~default:[] (Option.bind raised.stacktrace (fun (stack : Wire.Read.sentry_stack) -> stack.frames)))))
                  (Option.value ~default:[] (Option.bind found.event (fun (event : Wire.Read.sentry_event) -> event.exceptions))))
              (asked call From_sentry ~tool:"get_issue_details" Wire.Read.sentry_details_of_json
                 (Wire.sentry_issue_ask_to_json { organization_slug = org.slug; issue_id = id } :> Yojson.Safe.t)))
          org
    | Checks_failed ->
        Option.fold ~none:(Lwt.return_ok [])
          ~some:(fun (owner, repo, run_id) ->
            Lwt_result.map
              (fun (found : Wire.Read.github_logs) ->
                List.concat_map
                  (fun (log : Wire.Read.github_log) ->
                    let stamped line = match String.index_opt line ' ' with Some space when space > 20 && line.[4] = '-' -> String.sub line (space + 1) (String.length line - space - 1) | _ -> line in
                    let said = List.filter (fun line -> not (String.starts_with ~prefix:"##[" line)) (List.map stamped (lines ~most:400 (Option.value ~default:"" log.logs_content))) in
                    Option.fold ~none:[] ~some:(fun name -> [ "Job " ^ name ^ ":" ]) log.job_name @ List.filteri (fun index _ -> index >= List.length said - 12) said)
                  (Option.value ~default:[] found.logs))
              (asked call From_github ~tool:"get_job_logs" Wire.Read.github_logs_of_json
                 (Wire.github_logs_to_json { owner; repo; run_id; failed_only = true; return_content = true; tail_lines = 40 } :> Yojson.Safe.t)))
          (on_github ())
    | Review_requested ->
        Option.fold ~none:(Lwt.return_ok [])
          ~some:(fun (owner, repo, pull_number) ->
            Lwt_result.map
              (fun (found : Wire.Read.github_text) -> lines (Option.value ~default:"" found.body))
              (asked call From_github ~tool:"pull_request_read" Wire.Read.github_text_of_json (Wire.github_pull_to_json { owner; repo; method_ = "get"; pull_number } :> Yojson.Safe.t)))
          (on_github ())
    | Mentioned | Assigned_on_github ->
        Option.fold ~none:(Lwt.return_ok [])
          ~some:(fun (owner, repo, issue_number) ->
            Lwt_result.map
              (fun (found : Wire.Read.github_text) -> lines (Option.value ~default:"" found.body))
              (asked call From_github ~tool:"issue_read" Wire.Read.github_text_of_json (Wire.github_issue_to_json { owner; repo; method_ = "get"; issue_number } :> Yojson.Safe.t)))
          (on_github ())
    | Assigned_on_linear | Monitor_alerting | Payment_failed | Alert_firing -> Lwt.return_ok waiting.detail
  in
  Lwt.map (fun found -> { waiting with detail = List.map (clipped 240) (Result.value ~default:[] found) }) found
