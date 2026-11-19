module Slack = struct
  type t = {
    channels : (string * string * string) list;  (** Id, name, topic. *)
    history : (string * (string * string * string * int * string list) list) list;  (** Channel id and its messages: time, author, text, replies, reactions. *)
  }
end

module Jira = struct
  type t = { issues : (string * string * string * string * string * string * int * string) list  (** Key, type, summary, status, assignee, priority, points, description. *) }
end

module Miro = struct
  type t = {
    boards : (string * string) list;  (** Id, name. *)
    items : (string * string * string * string * string * int * int * int * int * string) list;  (** Board, id, type, text, color, x, y, width, height, parent frame. *)
  }
end

module Github = struct
  type t = {
    repository : string;
    pulls : (int * string * string * string * string * string * string) list;  (** Number, title, author, state, checks, review, issue. *)
  }
end

module Calendar = struct
  type t = { events : (string * string * string * string * string) list  (** Start, end, title, attendees, place. *) }
end

module Sentry = struct
  type t = {
    project : string;
    issues : (string * string * string * int * int * string * string) list;  (** Id, title, culprit, events, users, level, last seen. *)
    frames : (string * (string * string * int * int * string) list) list;  (** Issue id and its stack, innermost first: file, function, line, column, source line. *)
  }
end

module Notion = struct
  type t = { pages : (string * string * string * string * string) list  (** Id, title, author, updated, text. *) }
end

module Linear = struct
  type t = { issues : (string * string * string * string * string * string * string * string) list  (** Id, title, state, assignee, priority, project, Jira key, description. *) }
end

module Asana = struct
  type t = {
    projects : (string * string) list;  (** Gid, name. *)
    tasks : (string * string * string * string * string * string * string) list;  (** Gid, name, section, assignee, due, project gid, notes. *)
  }
end

module Trello = struct
  type t = {
    board : string;
    lists : (string * string) list;  (** Id, name. *)
    cards : (string * string * string * string * string * string list) list;  (** Id, list id, name, member, due, labels. *)
  }
end

module Confluence = struct
  type t = {
    spaces : (string * string) list;  (** Key, name. *)
    pages : (string * string * string * string * string * string) list;  (** Id, space, title, author, updated, body. *)
  }
end

module Figma = struct
  type t = {
    files : (string * string * string * string * (string * string * string list) list) list;  (** Key, name, last modified, editor, pages with their frames. *)
    comments : (string * string * string * string * string * string * [ `Open | `Resolved ]) list;  (** Id, file key, author, message, frame, created, thread. *)
  }
end

module Gdrive = struct
  type t = { files : (string * string * string * string * string * string) list  (** Id, name, MIME type, owner, modified, content. *) }
end

module Gmail = struct
  type t = {
    address : string;  (** The mailbox owner's address, the sender of sent mail. *)
    emails : (string * string * string * string * string * string * string list) list;  (** Id, from, to, subject, date, body, labels. *)
  }
end

module Zoom = struct
  type t = {
    meetings : (int * string * string * int * string * string) list;  (** Id, topic, start, minutes, host, agenda. *)
    recordings : (int * string * string * int * string) list;  (** Id, topic, start, minutes, summary. *)
  }
end

module Discord = struct
  type t = {
    server : string;
    members : int;
    channels : (string * string * string) list;  (** Id, name, topic. *)
    messages : (string * (string * string * string * string) list) list;  (** Channel id and its messages: id, author, content, timestamp. *)
  }
end

module Telegram = struct
  type t = {
    chats : (int * string * string * int) list;  (** Id, title, type, unread. *)
    messages : (int * (int * string * string * string) list) list;  (** Chat id and its messages: id, from, text, time. *)
  }
end

module Hubspot = struct
  type t = {
    companies : (string * string * string * string * string) list;  (** Id, name, city, contact, lifecycle stage. *)
    deals : (string * string * string * int * string * string * string) list;  (** Id, name, stage, amount, company id, owner, close date. *)
  }
end

module Zendesk = struct
  type t = {
    tickets : (int * string * string * string * string * string * string * string * string) list;
        (** Id, subject, status, priority, requester, assignee, created, Jira key, description. *)
    comments : (int * (string * string) list) list;  (** Ticket id and its replies: author, body. *)
  }
end

module Intercom = struct
  type t = {
    contacts : (string * string * string * string * int) list;  (** Id, name, email, city, sessions. *)
    conversations : (string * string * string * string * string * (string * string * string) list) list;
        (** Id, contact id, title, state, updated, parts: author, body, time. *)
  }
end

module Airtable = struct
  type t = {
    base : string;
    tables : (string * string * string list) list;  (** Id, name, field names. *)
    records : (string * string * string list) list;  (** Table id, record id, values in field order. *)
  }
end

module Gitlab = struct
  type t = {
    repository : string;
    merge_requests : (int * string * string * string * string * string) list;  (** Iid, title, author, state, source branch, issue. *)
    pipelines : (int * string * string * string * int * string * string) list;  (** Id, branch, status, stage, seconds, author, created. *)
  }
end

module Vercel = struct
  (** Which environment a deployment or a variable serves. *)
  type target = Production | Preview

  (** Vercel's [readyState]. *)
  type state = Queued | Building | Ready | Error | Canceled

  type team = { team_id : string; slug : string; team_name : string }

  (** What breaks a build: a variable its environment lacks, so a redeploy passes once it is set, or the code itself. *)
  type cause = Missing_env of string | Code

  type failure = { failed : string; cause : cause; log : string list }

  type deployment = {
    id : string;
    project : string;  (** The project's name. *)
    state : state;
    target : target;
    branch : string;
    sha : string;
    message : string;  (** The commit message. *)
    author : string;
    created : string;  (** UTC, "2026-11-18T08:43". *)
    seconds : int;  (** How long the build ran. *)
  }

  (** How Vercel keeps a variable's value. *)
  type secrecy = Sensitive | Encrypted | Plain

  type env = { key : string; value : string; targets : target list; secrecy : secrecy; updated : string }

  (** What a domain of a project serves. *)
  type serves = Production_domain | Branch of string | Redirect of string

  type domain = { domain : string; serves : serves }

  type project = { project_id : string; name : string; framework : string; repo : string; domains : domain list; envs : env list; updated : string }

  type t = { team : team; projects : project list; deployments : deployment list; failures : failure list }
end

module Datadog = struct
  (** Words that pick it, query, unit, 5-minute points from 08:00. *)
  type metric = string list * string * string * float list

  type t = {
    monitors : (int * string * string * string * string * string) list;  (** Id, name, service, query, priority, last triggered. *)
    statuses : (int * string) list;  (** Monitor id, status. *)
    metrics : metric * metric list;  (** The default metric first. *)
    logs : (string * string * string * string) list;  (** Time, service, status, message. *)
  }
end

module Pagerduty = struct
  type t = {
    incidents : (string * string * string * string * string * string) list;  (** Id, title, service, urgency, created, assignee. *)
    statuses : (string * string) list;  (** Incident id, status. *)
    oncalls : (string * int * string * string * string) list;  (** Schedule, level, user, start, end. *)
  }
end

module Grafana = struct
  (** Words that pick it, PromQL, unit, 10-minute points from 08:00. *)
  type query = string list * string * string * float list

  type t = {
    dashboards : (string * string * string * string list) list;  (** Uid, title, folder, tags. *)
    queries : query * query list;  (** The default query first. *)
    rules : (string * string * string * string * string) list;  (** Uid, title, state, service, pending period. *)
  }
end

module Kubernetes = struct
  (** How a troubled pod fares: its container keeps crashing, or it runs after some restarts. *)
  type health = Crashing of { reason : string; exit_code : int; restarts : int } | Restarted of int

  (** A pod of a deployment, by its index, that does not simply run; the others do. *)
  type trouble = { owner : string; index : int; health : health }

  type deployment = { name : string; namespace : string; hash : string; image : string; age : string; replicas : int }

  (** Whether an event is routine or a warning. *)
  type severity = Normal | Warning

  (** An event about a pod of a deployment; "{pod}" and "{node}" in the message stand for that pod and its node. *)
  type event = { about : string; pod : int; severity : severity; reason : string; message : string; age : string; count : int }

  type t = {
    cluster : string;
    nodes : string list;
    namespaces : (string * string) list;  (** Name, age. *)
    deployments : deployment list;
    troubles : trouble list;
    events : event list;
    logs : (string * string list) list;  (** Deployment and the log tail of its pods. *)
    quiet : string list;  (** The log tail of any other pod. *)
  }
end

module Postgres = struct
  (** Whether a column accepts NULL. *)
  type nullability = Nullable | Not_null

  type column = { column : string; kind : string; nullability : nullability; default : string option }

  (** What an index enforces. *)
  type uniqueness = Primary | Unique | Lookup

  type index = { index : string; on : string list; uniqueness : uniqueness }

  (** A foreign key: a column of this table that points at another table's column. *)
  type reference = { constraint_name : string; from : string; target : string; target_column : string }

  type table = { table : string; columns : column list; indexes : index list; references : reference list; rows : Yojson.Safe.t list list  (** In column order. *) }

  type t = { database : string; version : string; tables : table list }
end

module Stripe = struct
  type t = {
    currency : string;
    available : int;  (** In the currency's smallest unit, like every amount here. *)
    pending : int;
    intents : (string * int * string * string * string * string) list;  (** Id, amount, customer, description, status, error. *)
  }
end

module Aws = struct
  (** Words that pick it, namespace, metric, unit, 10-minute points from 08:00. *)
  type metric = string list * string * string * string * float list

  type lambda = { function_name : string; runtime : string; memory : int; timeout : int; modified : string }
  type bucket = { bucket : string; created : string }

  type t = {
    account : string;
    account_id : string;
    region : string;
    functions : lambda list;
    buckets : bucket list;
    instances : (string * string * string * string * int) list;  (** Id, name, type, zone, CPU percent. *)
    stopped : string list;  (** Ids of the instances that are stopped. *)
    alarms : (string * string * string * string * string * string) list;  (** Name, state, namespace, metric, threshold, since. *)
    metrics : metric * metric list;  (** The default metric first. *)
  }
end

module Cloudflare = struct
  (** Id, domain, plan, requests per day, threats. *)
  type zone = string * string * string * int * int

  type t = {
    zones : zone * zone list;  (** The default zone first. *)
    requests : float list;  (** 10-minute request counts of the first zone; other zones scale them by traffic. *)
    errors : float list;  (** 10-minute 5xx counts of the first zone. *)
    workers : (string * string * int * int * string) list;  (** Name, route, requests, errors, updated. *)
  }
end

module Actions = struct
  type run = [ `Queued | `In_progress | `Success | `Failure | `Cancelled ]
  type job = [ `Queued | `In_progress | `Success | `Failed_at of string ]

  type t = {
    repository : string;
    runs : (int * string * string * int option * string * string * int * string) list;  (** Id, workflow, branch, PR, event, actor, seconds, started. *)
    run_states : (int * run) list;
    jobs : (int * int * string * int) list;  (** Id, run id, name, seconds. *)
    job_states : (int * job) list;
    failures : (string * string list) list;  (** Failed step and the log lines of its job. *)
  }
end

module Launchdarkly = struct
  type t = {
    project : string;
    flags : (string * string * string * string * string) list;  (** Key, name, maintainer, issue, description. *)
    states : (string * ([ `On | `Off ] * int * string)) list;  (** Flag key, whether it serves, rollout percent, updated. *)
  }
end

module Posthog = struct
  (** An insight's data: funnel steps with user counts, or a trend from a start time in steps of minutes. *)
  type shape = Funnel of (string * int) list | Trend of { start : int * int; step : int; values : float list }

  type t = {
    project : string;
    insights : (int * string * string * string * shape) list;  (** Id, name, description, updated, data. *)
  }
end

module Docker = struct
  type t = {
    containers : (string * string * string * string) list;  (** Id, name, image, ports. *)
    states : (string * [ `Up of string | `Exited of int * string ]) list;  (** Container id and its state when not up for 2 hours. *)
    images : (string * string * string * string * string) list;  (** Id, repository, tag, size, created. *)
    logs : (string * string list) list;  (** Container name and its log tail. *)
    quiet : string list;  (** The log tail of any other container. *)
  }
end

(** One story told by all demo servers at once. *)
type t = {
  slack : Slack.t;
  jira : Jira.t;
  miro : Miro.t;
  github : Github.t;
  calendar : Calendar.t;
  sentry : Sentry.t;
  notion : Notion.t;
  linear : Linear.t;
  asana : Asana.t;
  trello : Trello.t;
  confluence : Confluence.t;
  figma : Figma.t;
  gdrive : Gdrive.t;
  gmail : Gmail.t;
  zoom : Zoom.t;
  discord : Discord.t;
  telegram : Telegram.t;
  hubspot : Hubspot.t;
  zendesk : Zendesk.t;
  intercom : Intercom.t;
  airtable : Airtable.t;
  gitlab : Gitlab.t;
  vercel : Vercel.t;
  datadog : Datadog.t;
  pagerduty : Pagerduty.t;
  grafana : Grafana.t;
  kubernetes : Kubernetes.t;
  postgres : Postgres.t;
  stripe : Stripe.t;
  aws : Aws.t;
  cloudflare : Cloudflare.t;
  actions : Actions.t;
  launchdarkly : Launchdarkly.t;
  posthog : Posthog.t;
  docker : Docker.t;
}
