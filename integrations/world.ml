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

  (** A check run a GitHub App reported on a pull request's head, outside the repository's own workflow runs. *)
  type check = { pull : int; name : string; app : string; conclusion : conclusion }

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
    checks : check list;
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

  (** One value in a row. *)
  type cell =
    | Text of string
    | Whole of int
    | Truth of bool
    | Nothing  (** SQL NULL. *)
    | Document of Yojson.Basic.t  (** A jsonb value, as its own type's derived codec writes it. *)

  type table = { table : string; columns : column list; indexes : index list; references : reference list; rows : cell list list  (** In column order. *) }

  type t = { database : string; version : string; tables : table list }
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
