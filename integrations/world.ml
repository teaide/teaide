module Slack = struct
  type t = {
    channels : (string * string * string) list;  (** Id, name, topic. *)
    history : (string * (string * string * string * int * string list) list) list;  (** Channel id and its messages: time, author, text, replies, reactions. *)
  }
end

(** The Atlassian Cloud site that Jira and Confluence both live on. *)
module Atlassian = struct
  type t = { cloud : string;  (** The site's cloudId. *) url : string; name : string }
end

module Jira = struct
  (** Jira's status categories, which order a board's columns. *)
  type category = To_do | In_progress | Done

  (** A workflow status; any status can move to any other, by the transition that bears its id. *)
  type status = { id : string; name : string; category : category }

  type sprint_state = Active | Future | Closed
  type sprint = { id : int; name : string; state : sprint_state; goal : string; starts : string; ends : string }
  type comment = { author : string; created : string; body : string }

  type issue = {
    key : string;
    kind : string;
    summary : string;
    status : string;
    assignee : string option;
    reporter : string;
    priority : string;
    points : int option;
    sprint : int option;
    labels : string list;
    created : string;  (** Like 2026-11-18T09:35, UTC. *)
    updated : string;
    description : string;
    comments : comment list;
  }

  type t = {
    project : string * string;  (** Key, name. *)
    me : string;  (** Who currentUser() is. *)
    people : string list;  (** Everyone with an account on the site. *)
    statuses : status list;  (** In board order. *)
    sprints : sprint list;
    issues : issue list;
  }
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
  (** Linear's status types, which order a team's columns. *)
  type kind = Backlog | Unstarted | Started | Completed | Canceled

  type status = { name : string; kind : kind }
  type phase = Previous | Current | Next
  type cycle = { number : int; name : string; phase : phase; starts : string; ends : string }
  type project = { name : string; lead : string; state : string;  (** planned, started, completed. *) target : string; summary : string }
  type comment = { author : string; created : string; body : string }

  type issue = {
    id : string;  (** The identifier, like UI-15. *)
    title : string;
    status : string;
    assignee : string option;
    priority : int;  (** 0 none, 1 urgent, 2 high, 3 medium, 4 low. *)
    project : string option;
    cycle : int option;
    labels : string list;
    created : string;
    updated : string;
    description : string;
    comments : comment list;
  }

  type t = {
    team : string * string;  (** Key, name. *)
    me : string;  (** Who "me" is. *)
    people : string list;
    statuses : status list;  (** In board order. *)
    cycles : cycle list;
    projects : project list;
    issues : issue list;
  }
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
  type space = { key : string; name : string; about : string }
  type comment = { author : string; created : string; body : string }

  type page = {
    id : string;
    space : string;  (** The space's key. *)
    parent : string option;  (** The page above it in the tree; a space's home page has none. *)
    title : string;
    author : string;
    updated : string;
    body : string;  (** Markdown. *)
    comments : comment list;
  }

  type t = { me : string;  (** Who writes new pages and comments. *) spaces : space list; pages : page list }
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
  type note = { author : string; created : string; body : string }

  (** One changed file of a merge request, with its unified diff. *)
  type change = { path : string; additions : int; deletions : int; patch : string }

  type merge_state = Opened | Merged | Closed

  type merge_request = {
    iid : int;
    title : string;
    author : string;
    state : merge_state;
    source : string;
    target : string;
    issue : string;  (** The Jira key it works on. *)
    description : string;
    labels : string list;
    reviewers : string list;
    approved_by : string list;
    changes : change list;
    notes : note list;
    created : string;
    updated : string;
  }

  type run = Created | Running | Success | Failed | Canceled | Skipped
  type job = { id : int; name : string; stage : string; status : run; seconds : int; log : string list }
  type pipeline = { id : int; branch : string; status : run; seconds : int; author : string; created : string; jobs : job list }
  type issue_state = Issue_opened | Issue_closed

  type issue = {
    iid : int;
    title : string;
    state : issue_state;
    author : string;
    assignee : string option;
    labels : string list;
    created : string;
    description : string;
    notes : note list;
  }

  type t = {
    repository : string;  (** The project's full path. *)
    me : string;  (** Who approves, merges and comments. *)
    merge_requests : merge_request list;
    pipelines : pipeline list;
    issues : issue list;
  }
end

module Vercel = struct
  type t = {
    repository : string;
    deployments : (string * string * string * string * string * string * string * string) list;
        (** Id, project, state, target, branch, commit, author, created. *)
    failures : (string * string list) list;  (** Deployment id and the build log lines of its failure. *)
  }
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
  type t = {
    namespace : string;
    deployments : (string * string * string * string * int) list;  (** Name, pod template hash, image, age, replicas. *)
    troubles : (string * int * string * string * int) list;  (** Deployment, pod index, status, ready, restarts; other pods run fine. *)
    logs : (string * string list) list;  (** Deployment and the log tail of its pods. *)
    quiet : string list;  (** The log tail of any other pod. *)
  }
end

module Postgres = struct
  type t = {
    database : string;
    tables : (string * (string * string) list * Yojson.Safe.t list list) list;  (** Name, columns with their types, rows in column order. *)
  }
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

  type t = {
    account : string;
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
  atlassian : Atlassian.t;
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
