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
  (** A comment on an issue, a pull request or a discussion: id, author login, ISO time, Markdown body. *)
  type comment = { id : int; author : string; at : string; body : string }

  (** Why an issue was closed. *)
  type reason = Completed | Not_planned

  (** Where an issue stands. *)
  type issue_state = Open | Closed of { by : string; at : string; reason : reason }

  type issue = {
    number : int;
    title : string;
    author : string;
    state : issue_state;
    labels : string list;
    assignees : string list;
    milestone : string option;
    created : string;
    body : string;
    comments : comment list;
    closing : int list;  (** Pull requests whose merge closes it. *)
  }

  (** Where a pull request stands. *)
  type pull_state = Draft | Ready | Merged of { by : string; at : string } | Shut of string  (** Closed unmerged at this time. *)

  type verdict = Approved | Changes_requested | Commented

  type review = { reviewer : string; verdict : verdict; at : string; body : string }

  (** Which side of a diff a review comment sits on. *)
  type side = Left | Right

  type resolution = Resolved | Unresolved

  (** A review thread on one line of a pull request's diff. *)
  type thread = { path : string; line : int; side : side; resolution : resolution; replies : comment list }

  type change = Added | Modified | Removed | Renamed of string  (** The previous path. *)

  (** A file a pull request changes, with its unified patch (hunks only, no file header). *)
  type file = { path : string; change : change; patch : string }

  type commit = { sha : string; message : string; author : string; date : string; files : string list }

  type pull = {
    number : int;
    title : string;
    author : string;
    state : pull_state;
    head : string;
    base : string;
    labels : string list;
    assignees : string list;
    requested : string list;  (** Reviewers asked and not yet answered. *)
    milestone : string option;
    created : string;
    body : string;
    commits : commit list;
    files : file list;
    reviews : review list;
    threads : thread list;
    comments : comment list;
  }

  (** How a finished step, job or run ended. *)
  type conclusion = Success | Failure | Cancelled | Skipped

  type progress = Queued | In_progress | Completed of conclusion

  (** One step of a job: its name, where it stands, seconds, and the lines it printed. *)
  type step = { name : string; progress : progress; seconds : int; output : string list }

  type job = { id : int; run : int; name : string; steps : step list }

  type run = {
    id : int;
    workflow : int;
    number : int;
    title : string;
    branch : string;
    sha : string;
    event : string;
    actor : string;
    started : string;
    progress : progress;
    pull : int option;
  }

  type workflow = { id : int; name : string; path : string }

  type artifact = { id : int; run : int; name : string; bytes : int }

  (** Whether a release is a draft, or published as a pre-release or a full one at a time. *)
  type publication = Unpublished | Prerelease of string | Published of string

  type release = { id : int; tag : string; name : string; author : string; publication : publication; body : string }

  (** What a notification is about: an issue or pull request by number, a workflow run, a release by tag, a discussion by number. *)
  type subject = Issue of int | Pull of int | Run of int | Tagged of string | Discussion of int

  type notification = { thread : string; subject : subject; title : string; reason : string; unread : [ `Unread | `Read ]; updated : string }

  (** A top-level discussion comment with its replies, and whether it was marked as the answer. *)
  type answer = { said : comment; chosen : [ `Answer | `Reply ]; replies : comment list }

  type discussion = { number : int; title : string; category : string; author : string; created : string; body : string; answers : answer list }

  (** An item of the project board: what it shows, its Status and Priority options. *)
  type card = { item : int; content : subject; status : string; priority : string }

  type project = { number : int; title : string; about : string; statuses : string list; priorities : string list; cards : card list }

  (** One repository told in full: what GitHub shows of it, and who uses the IDE. *)
  type t = {
    repository : string;  (** owner/name *)
    me : string;  (** The login of the person at the IDE. *)
    description : string;
    homepage : string;
    topics : string list;
    stars : int;
    forks : int;
    watchers : int;
    default_branch : string;
    branches : (string * string * [ `Protected | `Open ]) list;  (** Name, head commit, protection. *)
    tags : (string * string) list;  (** Name, commit. *)
    commits : commit list;  (** The default branch, newest first. *)
    labels : (string * string * string) list;  (** Name, colour as hex without #, description. *)
    collaborators : (string * string) list;  (** Login, role. *)
    issues : issue list;
    pulls : pull list;
    workflows : workflow list;
    runs : run list;
    jobs : job list;
    artifacts : artifact list;
    releases : release list;
    notifications : notification list;
    categories : string list;  (** Discussion categories. *)
    discussions : discussion list;
    project : project;
  }

  let sha seed = Digest.to_hex (Digest.string seed) ^ String.sub (Digest.to_hex (Digest.string (seed ^ "/"))) 0 8
end

module Calendar = struct
  type t = { events : (string * string * string * string * string) list  (** Start, end, title, attendees, place. *) }
end

module Sentry = struct
  (** One stack frame; a trace lists its frames outermost first and the crashing one last, as Sentry does. *)
  type frame = {
    file : string;
    call : string;  (** The function. *)
    line : int;
    column : int;
    code : string;  (** The source line. *)
    before : string list;  (** Source lines above it, nearest last. *)
    after : string list;  (** Source lines below it, nearest first. *)
  }

  (** Where an issue stands when the story starts. *)
  type status = Unresolved | Ignored | Resolved

  (** How urgent Sentry thinks an issue is. *)
  type priority = High | Medium | Low

  (** The level of an issue's events. *)
  type level = Fatal | Error | Warning

  (** A person in the organization; [update_issue] takes [user:<id>]. *)
  type member = { id : string; name : string; email : string }

  (** A commit Sentry knows from the repository. *)
  type commit = { sha : string; message : string; author : string; date : string }

  (** A comment on an issue. *)
  type note = { author : string; time : string; text : string }

  type issue = {
    id : string;  (** The short id, e.g. TAXONOMY-4F. *)
    title : string;
    culprit : string;  (** Where Sentry groups it, e.g. "app/api/posts/route.ts in GET". *)
    level : level;
    status : status;
    priority : priority;
    assignee : string option;  (** A member's name or a team's slug. *)
    events : int;
    users : int;
    first_seen : string;  (** ISO 8601 in UTC, like every time here. *)
    last_seen : string;
    release : string;  (** The version it was first seen in. *)
    request : string;  (** Method and URL of the failing request. *)
    frames : frame list;
    tags : (string * (string * int) list) list;  (** Tag key and its values with their event counts, most frequent first. *)
    cause : string option;  (** Seer's root cause. *)
    suspect : commit option;
    ticket : string option;  (** The Jira key linked to it. *)
    notes : note list;  (** Oldest first. *)
  }

  type deploy = { environment : string; started : string; finished : string }

  type release = {
    version : string;
    created : string;
    released : string option;  (** When it reached production, if it did. *)
    commits : commit list;  (** Newest first. *)
    deploys : deploy list;  (** Newest first. *)
  }

  type t = {
    organization : string;  (** The organization slug. *)
    region : string;  (** Its region URL. *)
    project : string;
    tracker : string;  (** The Jira site of the project, for links to tickets. *)
    you : member;  (** Who [whoami] says is signed in. *)
    members : member list;
    teams : (string * string) list;  (** Slug, id. *)
    reporters : (string * string * string) list;  (** People whose requests fail: name, email, city. *)
    issues : issue list;
    releases : release list;  (** Newest first. *)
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
  type t = {
    repository : string;
    deployments : (string * string * string * string * string * string * string * string) list;
        (** Id, project, state, target, branch, commit, author, created. *)
    failures : (string * string list) list;  (** Deployment id and the build log lines of its failure. *)
  }
end

module Datadog = struct
  (** One time series a metric query answers with. *)
  type metric = {
    words : string list;  (** A query that mentions any of them gets this series. *)
    query : string;  (** The metric query it stands for. *)
    name : string;  (** The metric name, as [search_datadog_metrics] lists it. *)
    unit : string;
    values : float list;  (** 5-minute points from [start]. *)
  }

  (** Where a monitor stands. *)
  type state = Alert | Warn | Ok | No_data

  (** Whether a monitor notifies. *)
  type sound = Notifying | Muted

  type monitor = {
    id : int;
    name : string;
    kind : string;  (** metric alert, log alert… *)
    service : string;
    query : string;
    message : string;
    priority : int;  (** 1 to 5. *)
    state : state;
    sound : sound;
    triggered : string option;  (** When it last triggered, ISO 8601 in UTC like every time here. *)
  }

  type log = { time : string; service : string; status : string; host : string; message : string }

  (** A dashboard widget: its title and the metric query it draws. *)
  type tile = { title : string; query : string }

  type dashboard = { id : string; title : string; about : string; author : string; modified : string; tiles : tile list }

  type t = {
    site : string;  (** The Datadog app URL. *)
    start : string;  (** When every series starts. *)
    monitors : monitor list;
    metrics : metric * metric list;  (** The series of a query nothing else matches first. *)
    logs : log list;  (** Newest first. *)
    dashboards : dashboard list;
  }
end

module Pagerduty = struct
  type user = { id : string; name : string; email : string; role : string; title : string; team : string  (** A team's id. *) }
  type team = { id : string; name : string; about : string }

  (** Who a rule of an escalation policy pages. *)
  type target = Person of string  (** A user's id. *) | Rota of string  (** A schedule's id. *)

  (** One level of an escalation policy: who is paged and how long until the next level. *)
  type rule = { minutes : int; targets : target list }

  type policy = { id : string; name : string; about : string; rules : rule list  (** Level 1 first. *) }

  type schedule = {
    id : string;
    name : string;
    about : string;
    zone : string;  (** IANA time zone. *)
    turn : int;  (** Days one person stays on call. *)
    since : string;  (** When the rotation started, ISO 8601 in UTC like every time here. *)
    rota : string list;  (** User ids in rotation order; the first is on call now. *)
    handoff : string;  (** When the shift of the one on call ends. *)
  }

  type service = { id : string; name : string; about : string; policy : string  (** An escalation policy's id. *); team : string }

  (** Where an incident stands when the story starts. *)
  type status = Triggered | Acknowledged of string  (** When. *) | Resolved of string  (** When. *)

  type urgency = High | Low

  type incident = {
    id : string;
    number : int;
    title : string;
    service : string;  (** A service's id. *)
    urgency : urgency;
    status : status;
    created : string;
    assignee : string;  (** A user's id. *)
    priority : string option;  (** P1 to P5. *)
    notes : (string * string * string) list;  (** Author's user id, when, text; oldest first. *)
  }

  type t = {
    you : string;  (** The signed-in user's id. *)
    users : user list;
    teams : team list;
    policies : policy list;
    schedules : schedule list;
    services : service list;
    incidents : incident list;  (** Newest first. *)
  }
end

module Grafana = struct
  (** One time series a PromQL expression answers with. *)
  type series = {
    words : string list;  (** An expression that mentions any of them gets this series. *)
    expr : string;  (** The PromQL it stands for. *)
    metric : string;  (** The metric name, as [list_prometheus_metric_names] lists it. *)
    labels : (string * string) list;
    values : float list;  (** 10-minute points from [start]. *)
  }

  (** How a panel draws its query. *)
  type drawing = Timeseries | Stat

  type panel = { title : string; drawing : drawing; expr : string; unit : string  (** A Grafana unit id, e.g. reqps. *) }

  (** Whether the person starred a dashboard. *)
  type pin = Starred | Plain

  type dashboard = {
    uid : string;
    title : string;
    about : string;
    folder : string;  (** A folder's uid. *)
    tags : string list;
    pin : pin;
    panels : panel list;
  }

  (** Where an alert rule stands. *)
  type state = Firing | Pending | Normal

  type rule = {
    uid : string;
    title : string;
    state : state;
    folder : string;  (** A folder's uid. *)
    group : string;
    wait : string;  (** The pending period as a Go duration, e.g. 5m0s. *)
    expr : string;
    labels : (string * string) list;
    summary : string;
  }

  type datasource = { uid : string; name : string; kind : string  (** prometheus, loki… *) }

  type t = {
    site : string;  (** The Grafana base URL. *)
    start : string;  (** When every series starts, ISO 8601 in UTC. *)
    datasources : datasource list;  (** The default one first. *)
    folders : (string * string) list;  (** Uid, title. *)
    dashboards : dashboard list;
    series : series * series list;  (** The series of an expression nothing else matches first. *)
    rules : rule list;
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
