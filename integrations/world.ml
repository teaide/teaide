module Slack = struct
  (** An emoji reaction by its Slack name ("eyes", "+1") and the ids of the users who added it. *)
  type reaction = { emoji : string; users : string list }

  (** One post; [ts] is Slack's "seconds.micros" timestamp, unique in its channel. *)
  type post = { ts : string; user : string; text : string; reactions : reaction list }

  (** A message in a channel and the replies of its thread, oldest first. *)
  type message = { post : post; replies : post list }

  type visibility = Public | Private

  type member = Person | Bot

  type user = { id : string; handle : string; real_name : string; title : string; email : string; tz : string; status : string; member : member }

  (** A channel the person is in; [unread] counts the messages they have not seen. *)
  type channel = { id : string; name : string; topic : string; purpose : string; visibility : visibility; unread : int; messages : message list }

  type t = { me : string; users : user list; channels : channel list }  (** [me]: the id of the person whose token the server uses. *)

  let at clock =
    let seconds =
      match List.map int_of_string (String.split_on_char ':' clock) with
      | [ hours; minutes ] -> (hours * 3600) + (minutes * 60)
      | [ hours; minutes; seconds ] -> (hours * 3600) + (minutes * 60) + seconds
      | _ -> invalid_arg clock
    in
    Printf.sprintf "%d.000100" (1794960000 + seconds)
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
  type response = Needs_action | Accepted | Tentative | Declined

  type attendee = { email : string; name : string; response : response }

  (** An event of one calendar; [start] and [finish] are local ISO 8601 times, [conference] a meeting link or "". *)
  type event = {
    id : string;
    calendar : string;
    summary : string;
    description : string;
    location : string;
    start : string;
    finish : string;
    organizer : string;
    attendees : attendee list;
    conference : string;
  }

  (** A calendar the person sees; its id is an email address, the primary one their own. *)
  type calendar = { id : string; summary : string; description : string }

  type t = { me : string; time_zone : string; calendars : calendar * calendar list; events : event list }  (** The primary calendar first. *)
end

module Sentry = struct
  type t = {
    project : string;
    issues : (string * string * string * int * int * string * string) list;  (** Id, title, culprit, events, users, level, last seen. *)
    frames : (string * (string * string * int * int * string) list) list;  (** Issue id and its stack, innermost first: file, function, line, column, source line. *)
  }
end

module Notion = struct
  (** One block of a page body, in Notion's own kinds. *)
  type block =
    | Heading of string
    | Paragraph of string
    | Bullet of string
    | Todo of [ `Checked | `Unchecked ] * string
    | Quote of string
    | Callout of string
    | Code of string
    | Table of string list list  (** Rows of cells, the header row first. *)
    | Subpage of string  (** A child page, by id. *)
    | Database of string  (** A child database, by id. *)

  (** Where a page lives. *)
  type parent =
    | Workspace
    | Under of string  (** A child of the page with this id. *)
    | Row of string  (** A row of the database with this id. *)

  type page = {
    id : string;  (** 32 hexadecimal digits, as in a Notion URL. *)
    title : string;
    icon : string;
    parent : parent;
    author : string;
    edited : string;  (** ISO 8601. *)
    properties : (string * string) list;  (** A row's values by column name; a date column under Notion's `date:<Name>:start`. *)
    blocks : block list;
  }

  (** What a database column holds. *)
  type kind =
    | Title
    | Status of { to_do : string list; in_progress : string list; complete : string list }
    | Select of string list
    | Date
    | Text

  type database = {
    id : string;
    source : string;  (** The data source's UUID. *)
    title : string;
    parent : string;  (** The page it sits on. *)
    columns : (string * kind) list;
  }

  type comment = { author : string; created : string; text : string }

  type discussion = {
    id : string;
    page : string;
    anchor : string;  (** The page text it is attached to; empty on a page-level discussion. *)
    state : [ `Open | `Resolved ];
    comments : comment list;  (** Oldest first. *)
  }

  type t = { pages : page list; databases : database list; discussions : discussion list }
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
  type permission = { role : string; kind : string; name : string; email : string }

  (** A file or a folder (MIME type application/vnd.google-apps.folder); [parent] is a folder id or "root", times are RFC 3339. *)
  type file = {
    id : string;
    title : string;
    parent : string;
    mime : string;
    owner : string;
    created : string;
    modified : string;
    description : string;
    content : string;
    shared : permission list;
  }

  type t = { me : string; files : file list }  (** [me]: the email of the person whose Drive it is. *)
end

module Gmail = struct
  (** One message; [date] is "YYYY-MM-DD HH:MM", [labels] are label ids. *)
  type message = { id : string; sender : string; recipients : string list; cc : string list; subject : string; date : string; body : string; labels : string list }

  type thread = { id : string; messages : message list }  (** Oldest message first. *)

  type label = { id : string; name : string }

  type t = { address : string; labels : label list; threads : thread list }  (** [address]: the mailbox owner's, the sender of drafts. *)
end

module Zoom = struct
  type line = { at : string; speaker : string; text : string }

  (** What Zoom keeps of a meeting that was recorded: the AI summary, next steps and the transcript. *)
  type recap = { summary : string; next_steps : string list; transcript : line list }

  (** A meeting; [start] is local ISO 8601. An upcoming one has no recap yet. *)
  type meeting = { id : int; topic : string; start : string; minutes : int; host : string; agenda : string; recap : recap option }

  type t = { meetings : meeting list }
end

module Discord = struct
  type member = { id : string; name : string; roles : string list }

  type message = { id : string; author : string; content : string; timestamp : string; reactions : (string * int) list }  (** [author]: a member id. *)

  type channel = { id : string; name : string; topic : string; messages : message list }  (** Oldest message first. *)

  type t = { guild : string; server : string; me : string; members : member list; channels : channel list }  (** [me]: the bot's member id. *)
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
  type customer = { id : string; name : string; email : string; description : string; created : int  (** Unix seconds, like every time here. *) }

  type price = { id : string; nickname : string; product : string; amount : int; interval : [ `Month | `Year ] }

  (** Why a payment did not go through, as Stripe's last_payment_error has it. *)
  type failure = { code : string; decline_code : string; message : string }

  (** Where a payment stands. *)
  type outcome = Succeeded | Processing | Failed of failure | Canceled

  type intent = {
    id : string;
    amount : int;  (** In the currency's smallest unit, like every amount here. *)
    customer : string;
    description : string;
    outcome : outcome;
    created : int;
    subscription : string;  (** The subscription it paid for; empty for a one-off payment. *)
  }

  (** Where a subscription stands, and whether it ends at the period's end. *)
  type standing = Active of [ `Renews | `Ends_at_period_end ] | Past_due | Canceled of int  (** When it was canceled. *)

  type subscription = { id : string; customer : string; price : string; item : string; standing : standing; created : int; period_end : int }

  type t = {
    account : string;  (** The stripe_context of the one account. *)
    name : string;
    currency : string;
    available : int;
    pending : int;
    customers : customer list;
    prices : price list;
    subscriptions : subscription list;
    intents : intent list;  (** Newest first. *)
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
  (** A targeting rule that serves true: the attribute, the operator and the values it matches. *)
  type rule = { description : string; attribute : string; op : string; values : string list }

  (** What one environment serves for a flag. *)
  type serving = {
    state : [ `On | `Off ];
    rollout : int;  (** Percent of contexts the default rule serves true to. *)
    updated : string;  (** ISO 8601. *)
    rules : rule list;
    targets : string list;  (** Context keys that always get true. *)
  }

  type flag = {
    key : string;
    name : string;
    maintainer : string;
    description : string;
    tags : string list;  (** The issue key among them. *)
    environments : (string * serving) list;  (** By environment key. *)
  }

  type t = { project : string; title : string; environments : (string * string) list;  (** Key and name, the critical one first. *) flags : flag list }
end

module Posthog = struct
  (** An insight's data: funnel steps with user counts, or a trend from a start time in steps of minutes. *)
  type shape = Funnel of (string * int) list | Trend of { start : int * int; step : int; values : float list }

  type flag = { id : int; key : string; name : string; active : [ `Active | `Inactive ]; rollout : int;  (** Percent of users. *) tags : string list }

  type t = {
    project : string;
    insights : (int * string * string * string * shape) list;  (** Id, name, description, updated, data. *)
    flags : flag list;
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
