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
