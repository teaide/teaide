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
    | Some slug when slug <> world.organization -> failure "unknown_organization" (`String slug) ("No organization " ^ slug)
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
          ~none:(failure "missing_argument" (`String "issueId") "Missing argument issueId or issueUrl")
          ~some:(fun id -> Option.fold ~none:(Stdlib.Error (Tool.unknown "issue" (`String id))) ~some:k (List.find_opt (fun (issue : issue) -> issue.id = id) world.issues))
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
    `Assoc
      [
        ("id", `String (string_of_int (5000 + n)));
        ("email", `String mail);
        ("username", `Null);
        ("name", `String name);
        ("ipAddress", `String (Printf.sprintf "203.0.113.%d" (10 + n)));
        ("geo", `Assoc [ ("countryCode", `Null); ("city", `String city); ("region", `Null) ]);
      ]
  in
  let tags_json tags = `List (List.map (fun (key, value) -> `Assoc [ ("key", `String key); ("value", `String value) ]) tags) in
  let location issue = Option.map (fun (frame : frame) -> Printf.sprintf "%s:%d" frame.file frame.line) (crashing issue) in
  let summary (issue : issue) =
    let now = triage issue in
    `Assoc
      [
        ("shortId", `String issue.id);
        ("title", `String issue.title);
        ("url", `String (issue_url issue));
        ("status", `String (status_name now.standing));
        ("substatus", substatus issue now.standing);
        ("issueCategory", `String "error");
        ("occurrences", `Int issue.events);
        ("usersImpacted", `Int issue.users);
        ("assignedTo", nullable text now.assignee);
        ("assigneeEmail", nullable text (Option.bind now.assignee email));
        ("reporter", `Null);
        ("firstSeen", `String issue.first_seen);
        ("lastSeen", `String issue.last_seen);
        ("culprit", `String issue.culprit);
        ("seerActionability", `String (if Option.is_some issue.cause then "high" else "low"));
        ("projectSlug", `String world.project);
      ]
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
    | other -> failure "invalid_ignore_mode" (`String other) ("No ignore mode " ^ other)
  in
  let release_json (release : release) =
    let touched = List.filter (fun (issue : issue) -> issue.release = release.version || has_tag issue "release" release.version) world.issues in
    let earliest pick better = List.fold_left (fun best (issue : issue) -> match best with Some b when better b (pick issue) -> best | _ -> Some (pick issue)) None touched in
    [
      ("version", `String release.version);
      ("dateCreated", `String release.created);
      ("dateReleased", nullable text release.released);
      ("firstEvent", nullable text (earliest (fun issue -> issue.first_seen) (fun best seen -> best <= seen)));
      ("lastEvent", nullable text (earliest (fun issue -> issue.last_seen) (fun best seen -> best >= seen)));
      ("newIssues", `Int (List.length (List.filter (fun (issue : issue) -> issue.release = release.version) world.issues)));
      ("projects", `List [ `String world.project ]);
    ]
  in
  let commit_json (commit : commit) =
    `Assoc [ ("id", `String commit.sha); ("message", `String commit.message); ("author", `String commit.author); ("dateCreated", `String commit.date) ]
  in
  let deploy_json (release : release) i (deploy : deploy) =
    `Assoc
      [
        ("id", `String (Printf.sprintf "%d" (900 + (100 * List.length world.releases) - i)));
        ("environment", `String deploy.environment);
        ("dateStarted", `String deploy.started);
        ("dateFinished", `String deploy.finished);
        ("name", `String (release.version ^ " to " ^ deploy.environment));
        ("url", `Null);
      ]
  in
  let entry_json (entry : entry) =
    `Assoc
      [
        ("id", `String entry.id);
        ("type", `String entry.kind);
        ("author", `String entry.author);
        ("dateCreated", `String entry.time);
        ("commentId", if entry.kind = "note" then `String entry.id else `Null);
        ("text", nullable text entry.text);
      ]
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
            (`Assoc
               [
                 ("user", `Assoc [ ("id", `String world.you.id); ("name", `String world.you.name); ("email", `String world.you.email) ]);
                 ("sessionConstraints", `Null);
               ]));
    };
    {
      name = "find_organizations";
      about = "List or search the Sentry organizations the user can access, with each one's slug and region URL.";
      access = Tool.Reads;
      fields = [ By_fields.optional "query" `String "Part of the slug."; By_fields.optional "cursor" `String "The next page." ];
      run =
        (fun arguments ->
          Ok
            (`Assoc
               [
                 ( "organizations",
                   `List
                     (if contains world.organization (Option.value ~default:"" (By_fields.text arguments "query")) then
                        [ `Assoc [ ("slug", `String world.organization); ("webUrl", `String web); ("regionUrl", `String world.region) ] ]
                      else []) );
                 ("hasMore", `Bool false);
                 ("nextCursor", `Null);
               ]));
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
                (`Assoc
                   [
                     ( "projects",
                       `List
                         (if contains world.project (Option.value ~default:"" (By_fields.text arguments "query")) then [ `Assoc [ ("slug", `String world.project) ] ]
                          else []) );
                     ("hasMore", `Bool false);
                     ("nextCursor", `Null);
                   ])));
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
                (`Assoc
                   [
                     ( "teams",
                       `List
                         (List.filter_map
                            (fun (slug, id) -> if contains slug query then Some (`Assoc [ ("slug", `String slug); ("id", `String id) ]) else None)
                            world.teams) );
                     ("hasMore", `Bool false);
                     ("nextCursor", `Null);
                   ])));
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
                (`Assoc
                   [
                     ("query", `String query);
                     ("explanation", `Null);
                     ( "executedSearch",
                       `Assoc [ ("query", `String query); ("sort", `String sort); ("period", `String period); ("projectSlugOrId", nullable text project) ] );
                     ("url", `String (web ^ "/issues/?query=" ^ query));
                     ("presentationHint", `String "");
                     ("notes", `List []);
                     ("issues", `List (List.map summary issues));
                     ("suggestedActions", `List []);
                   ])));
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
                | None -> Option.to_result ~none:(Tool.unknown "event" (`String issue.id)) (List.nth_opt events 0)
                | Some wanted -> Option.to_result ~none:(Tool.unknown "event" (`String wanted)) (List.find_opt (fun (id, _, _, _) -> id = wanted) events)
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
                  `Assoc
                    [
                      ( "issue",
                        `Assoc
                          [
                            ("shortId", `String issue.id);
                            ("title", `String issue.title);
                            ("culprit", `String issue.culprit);
                            ("firstSeen", `String issue.first_seen);
                            ("lastSeen", `String issue.last_seen);
                            ("occurrences", `Int issue.events);
                            ("usersImpacted", `Int issue.users);
                            ("status", `String (status_name now.standing));
                            ("substatus", substatus issue now.standing);
                            ("assignedTo", nullable text now.assignee);
                            ("issueType", `String "error");
                            ("issueCategory", `String "error");
                            ("seerActionability", `String (if Option.is_some issue.cause then "high" else "low"));
                            ("platform", `String "node");
                            ("project", `String world.project);
                            ("url", `String (issue_url issue));
                            ("location", `Null);
                            ("queryPattern", `Null);
                          ] );
                      ( "relatedIssues",
                        `Assoc
                          [
                            ( "issues",
                              `List
                                (List.filter_map
                                   (fun (other : issue) ->
                                     if other.id <> issue.id && other.title = issue.title then
                                       Some
                                         (`Assoc
                                           [
                                             ("shortId", `String other.id);
                                             ("title", `String other.title);
                                             ("status", `String (status_name (triage other).standing));
                                             ("project", `String world.project);
                                             ("relations", `List [ `String "similar_stacktrace" ]);
                                           ])
                                     else None)
                                   world.issues) );
                            ("unavailableTypes", `List []);
                          ] );
                      ( "event",
                        `Assoc
                          [
                            ("id", `String id);
                            ("type", `String "error");
                            ("occurredAt", `String (iso moment));
                            ("platform", `String "node");
                            ("message", `Null);
                            ( "exceptions",
                              `List
                                [
                                  `Assoc
                                    [
                                      ("type", `String kind);
                                      ("value", `String value);
                                      ("module", `Null);
                                      ("mechanism", `Assoc [ ("type", `String "generic"); ("handled", `Bool false) ]);
                                      ( "stacktrace",
                                        `Assoc
                                          [
                                            ( "frames",
                                              `List
                                                (List.map
                                                   (fun (frame : frame) ->
                                                     `Assoc
                                                       [
                                                         ("filename", `String frame.file);
                                                         ("function", `String frame.call);
                                                         ("lineNo", `Int frame.line);
                                                         ("colNo", `Int frame.column);
                                                         ("inApp", `Bool (in_app frame));
                                                         ("contextLine", `String frame.code);
                                                         ("preContext", `List (lines frame.before));
                                                         ("postContext", `List (lines frame.after));
                                                       ])
                                                   issue.frames) );
                                            ("framesOmitted", `Null);
                                          ] );
                                    ];
                                ] );
                            ("threads", `Null);
                            ("threadCount", `Int 0);
                            ("crashedThread", `Null);
                            ("request", `Assoc [ ("method", `String meth); ("url", `String url) ]);
                            ("csp", `Null);
                            ("performance", `Null);
                            ("metricAlert", `Null);
                            ("evidence", `Null);
                            ("user", user_json user);
                            ("tags", tags_json tags);
                            ("extra", `Null);
                            ("contexts", `Null);
                          ] );
                      ( "seer",
                        nullable
                          (fun cause -> `Assoc [ ("status", `String "COMPLETED"); ("rootCause", `String cause); ("solution", `Null); ("failureReason", `Null) ])
                          issue.cause );
                      ( "codeLocation",
                        nullable
                          (fun (frame : frame) ->
                            `Assoc [ ("repository", `Null); ("path", `String frame.file); ("line", `Int frame.line); ("url", `String (issue_url issue)) ])
                          (crashing issue) );
                      ( "suspectCommit",
                        nullable
                          (fun (commit : commit) ->
                            `Assoc
                              [
                                ("id", `String commit.sha);
                                ("message", `String commit.message);
                                ("author", `String commit.author);
                                ("suspectCommitType", `String "via commit in release");
                              ])
                          issue.suspect );
                      ("replays", `Null);
                      ( "externalIssues",
                        `List
                          (Option.to_list
                             (Option.map
                                (fun key ->
                                  `Assoc [ ("serviceType", `String "jira"); ("displayName", `String key); ("webUrl", `String (world.tracker ^ "/browse/" ^ key)) ])
                                issue.ticket)) );
                      ("aiConversations", `Null);
                      ("suggestedActions", `List []);
                    ])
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
                (`Assoc
                   [
                     ("query", `String query);
                     ("explanation", `Null);
                     ( "executedSearch",
                       `Assoc
                         [
                           ("issueId", `String issue.id);
                           ("query", `String query);
                           ( "timeRange",
                             `Assoc [ ("statsPeriod", `String (Option.value ~default:"14d" (By_fields.text arguments "period"))); ("start", `Null); ("end", `Null) ] );
                         ] );
                     ("url", `String (issue_url issue ^ "events/"));
                     ("issueUrl", `String (issue_url issue));
                     ("presentationHint", `String "");
                     ("notes", `List []);
                     ( "events",
                       `List
                         (List.map
                            (fun (id, moment, user, tags) ->
                              `Assoc
                                [
                                  ("id", `String id);
                                  ("url", `String (issue_url issue ^ "events/" ^ id ^ "/"));
                                  ("eventType", `String "error");
                                  ("title", `String issue.title);
                                  ("message", `Null);
                                  ("culprit", `String issue.culprit);
                                  ("location", nullable text (location issue));
                                  ("platform", `String "node");
                                  ("dateCreated", `String (iso moment));
                                  ("user", user_json user);
                                  ("tags", tags_json tags);
                                ])
                            events) );
                     ("suggestedActions", `List []);
                   ])));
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
                    ~none:(Stdlib.Error (Tool.unknown "tag" (`String key)))
                    ~some:(fun values ->
                      Ok
                        (`Assoc
                           [
                             ( "tag",
                               `Assoc
                                 [
                                   ("key", `String key);
                                   ("name", `String (String.capitalize_ascii key));
                                   ("totalValues", `Int (List.fold_left (fun sum (_, count) -> sum + count) 0 values));
                                   ( "topValues",
                                     `List
                                       (List.map
                                          (fun (value, count) ->
                                            `Assoc
                                              [ ("value", `String value); ("count", `Int count); ("firstSeen", `String issue.first_seen); ("lastSeen", `String issue.last_seen) ])
                                          values) );
                                 ] );
                           ]))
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
                (`Assoc
                   [
                     ("organizationSlug", `String world.organization);
                     ("issueId", `String issue.id);
                     ("issueUrl", `String (issue_url issue));
                     ("activity", `List (List.map entry_json activity));
                     ( "comments",
                       By_fields.flag arguments "includeComments"
                         ~set:(`List (List.map entry_json (List.filter (fun entry -> entry.kind = "note") activity)))
                         ~unset:`Null );
                   ])));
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
                  `Assoc
                    [
                      ("organizationSlug", `String world.organization);
                      ("issueId", `String issue.id);
                      ("issueUrl", `String (issue_url issue));
                      ( "note",
                        `Assoc [ ("id", `String entry.id); ("type", `String "note"); ("author", `String entry.author); ("dateCreated", `String entry.time); ("text", `String said) ] );
                    ])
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
                    else Stdlib.Error (Tool.unknown "release" (`String version))
                | _, _, Some version -> failure "release_needs_resolved" (`String version) "inRelease needs status resolved"
                | Some "resolvedInNextRelease", _, None -> Ok (Some (Fixed latest, "set_resolved_in_release", latest))
                | Some "unresolved", _, None -> Ok (Some (Open, "set_unresolved", None))
                | (Some "ignored", _, None | None, Some _, None) -> Result.map (fun mode -> Some (Muted mode, "set_ignored", Some mode)) (ignored arguments)
                | Some other, _, None -> failure "invalid_status" (`String other) ("No status " ^ other)
                | None, None, None -> Ok None
              in
              let assignee =
                match arguments with
                | `Assoc fields -> (
                    match List.assoc_opt "assignedTo" fields with
                    | None -> Ok None
                    | Some `Null -> Ok (Some None)
                    | Some (`String who) -> (
                        match String.split_on_char ':' who with
                        | [ "user"; id ] ->
                            Option.fold ~none:(Stdlib.Error (Tool.unknown "assignee" (`String who))) ~some:(fun (member : member) -> Ok (Some (Some member.name)))
                              (List.find_opt (fun (member : member) -> member.id = id) people)
                        | [ "team"; id ] ->
                            Option.fold ~none:(Stdlib.Error (Tool.unknown "assignee" (`String who))) ~some:(fun (slug, _) -> Ok (Some (Some slug)))
                              (List.find_opt (fun (slug, number) -> slug = id || number = id) world.teams)
                        | _ -> Stdlib.Error (Tool.unknown "assignee" (`String who)))
                    | Some other -> Stdlib.Error (Tool.unknown "assignee" (`String (Yojson.Safe.to_string other))))
                | _ -> Ok None
              in
              let priority =
                match By_fields.text arguments "priority" with
                | None -> Ok None
                | Some "high" -> Ok (Some High)
                | Some "medium" -> Ok (Some Medium)
                | Some "low" -> Ok (Some Low)
                | Some other -> failure "invalid_priority" (`String other) ("No priority " ^ other)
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
                          let change differs from to_ = if differs then `Assoc [ ("from", from); ("to", to_) ] else `Null in
                          `Assoc
                            [
                              ("organizationSlug", `String world.organization);
                              ("issueId", `String issue.id);
                              ("title", `String issue.title);
                              ("issueUrl", `String (issue_url issue));
                              ("updated", `Bool (Option.is_some status || Option.is_some assignee || Option.is_some priority));
                              ( "changes",
                                `Assoc
                                  [
                                    ( "status",
                                      change (status_name standing <> status_name before.standing) (`String (status_name before.standing)) (`String (status_name standing)) );
                                    ("ignoreBehavior", change (behaviour standing <> behaviour before.standing) (behaviour before.standing) (behaviour standing));
                                    ("assignedTo", change (owner <> before.assignee) (`String (owner_name before.assignee)) (`String (owner_name owner)));
                                    ("priority", change (rank <> before.priority) (`String (priority_name before.priority)) (`String (priority_name rank)));
                                  ] );
                              ( "current",
                                `Assoc
                                  [
                                    ("status", `String (status_name standing));
                                    ("ignoreBehavior", behaviour standing);
                                    ("assignedTo", `String (owner_name owner));
                                    ("priority", `String (priority_name rank));
                                  ] );
                              ("effect", `Null);
                              ( "reasonComment",
                                nullable (fun (said, _) -> `Assoc [ ("status", `String "posted"); ("text", `String said); ("error", `Null) ]) reason );
                            ])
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
                (`Assoc
                   [
                     ( "releases",
                       `List
                         (List.filter_map
                            (fun (release : release) ->
                              if contains release.version query then
                                Some
                                  (`Assoc
                                    (release_json release
                                    @ [
                                        ("lastCommit", nullable commit_json (List.nth_opt release.commits 0));
                                        ("lastDeploy", nullable (deploy_json release 0) (List.nth_opt release.deploys 0));
                                      ]))
                              else None)
                            world.releases) );
                     ("hasMore", `Bool false);
                   ])));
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
                    ~none:(Stdlib.Error (Tool.unknown "release" (`String version)))
                    ~some:(fun (release : release) ->
                      let short = match String.index_opt version '@' with Some at -> String.sub version (at + 1) (String.length version - at - 1) | None -> version in
                      let wanted key listed = By_fields.flag arguments key ~set:(`List listed) ~unset:`Null in
                      Ok
                        (`Assoc
                           [
                             ( "release",
                               `Assoc
                                 ([ ("id", `String (Digest.to_hex (Digest.string version))) ]
                                 @ release_json release
                                 @ [
                                     ("shortVersion", `String short);
                                     ("url", `String (web ^ "/releases/" ^ version ^ "/"));
                                     ("lastCommit", nullable commit_json (List.nth_opt release.commits 0));
                                   ]) );
                             ("health", `Null);
                             ("deploys", wanted "includeDeploys" (List.mapi (deploy_json release) release.deploys));
                             ( "commits",
                               wanted "includeCommits"
                                 (List.map
                                    (fun (commit : commit) ->
                                      `Assoc
                                        [
                                          ("id", `String commit.sha);
                                          ("message", `String commit.message);
                                          ("author", `String commit.author);
                                          ("repository", `Null);
                                          ("dateCreated", `String commit.date);
                                        ])
                                    release.commits) );
                           ]))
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
                match Yojson.Safe.Util.member "fields" arguments with
                | `List fields -> List.filter_map Yojson.Safe.Util.to_string_option fields
                | _ -> []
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
                | "environment" -> Option.fold ~none:`Null ~some:(fun values -> nullable (fun (value, _) -> `String value) (List.nth_opt values 0)) (List.assoc_opt "environment" issue.tags)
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
                    `Assoc
                      [
                        ("yAxis", `String "count()");
                        ("interval", `String (match step with 86400 -> "1d" | 60 -> "1m" | _ -> "1h"));
                        ("total", `Int total);
                        ("totalIncludesIncompleteBuckets", `Bool false);
                        ("peak", nullable (fun (time, value) -> `Assoc [ ("time", `String time); ("value", `Int value) ]) peak);
                        ("ingestion", `Null);
                        ("bucketCount", `Int count);
                        ( "buckets",
                          `List
                            (List.map
                               (fun (time, value) -> `Assoc [ ("time", `String time); ("value", `Int value); ("incomplete", `Bool false); ("outsideRetention", `Bool false) ])
                               buckets) );
                      ] )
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
                           `Assoc
                             [
                               ( "values",
                                 `Assoc
                                   (List.combine groups key
                                   @ List.filter_map
                                       (fun field ->
                                         match field with
                                         | "count()" -> Some (field, `Int events)
                                         | "count_unique(user)" -> Some (field, `Int users)
                                         | _ -> None)
                                       asked) );
                               ("links", `Assoc [ ("issueUrl", nullable text link) ]);
                             ]),
                    `Null )
                else
                  let columns = if asked = [] then [ "issue"; "title"; "project"; "timestamp"; "level"; "message"; "culprit"; "user.email" ] else asked in
                  let latest =
                    List.stable_sort (fun (_, (_, a, _, _)) (_, (_, b, _, _)) -> compare b a) (List.map (fun (issue : issue) -> (issue, sample issue 0)) issues)
                  in
                  ( "samples",
                    List.filteri (fun i _ -> i < limit arguments 10) latest
                    |> List.map (fun ((issue : issue), (_, moment, (_, mail, _, _), _)) ->
                           `Assoc
                             [
                               ( "values",
                                 `Assoc
                                   (List.map
                                      (fun field ->
                                        ( field,
                                          match field with
                                          | "timestamp" -> `String (iso moment)
                                          | "message" -> `String issue.title
                                          | "user.email" -> `String mail
                                          | other -> value_of issue other ))
                                      columns) );
                               ("links", `Assoc [ ("issueUrl", `String (issue_url issue)) ]);
                             ]),
                    `Null )
              in
              Ok
                (`Assoc
                   [
                     ("query", `String query);
                     ("explanation", `Null);
                     ( "executedSearch",
                       `Assoc
                         [
                           ("dataset", `String "errors");
                           ("query", `String query);
                           ("fields", `List (List.map text asked));
                           ("sort", nullable text (By_fields.text arguments "sort"));
                           ("timeRange", `Assoc [ ("statsPeriod", `String period); ("start", `Null); ("end", `Null) ]);
                         ] );
                     ("url", `String (web ^ "/explore/discover/homepage/?dataset=errors&query=" ^ query));
                     ("presentationHint", `String "");
                     ("notes", `List []);
                     ("resultType", `String result_type);
                     ("results", `List results);
                     ("timeSeries", series);
                     ("suggestedActions", `List []);
                   ])));
    };
  ]
