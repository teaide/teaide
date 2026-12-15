(** PagerDuty's MCP server (mcp.pagerduty.com, PagerDuty/pagerduty-mcp-server) over a demo world: its tool names, arguments and answers. *)

(** One line of an incident's timeline. *)
type entry = { kind : string; time : string; agent : string  (** A user's id, or "" for PagerDuty itself. *); text : string }

(** An incident as the person changes it. *)
type live = {
  status : World.Pagerduty.status;
  urgency : World.Pagerduty.urgency;
  assignee : string;
  level : int;  (** The escalation level it is at. *)
  updated : string;
  notes : (string * string * string * string) list;  (** Id, author's user id, when, text; oldest first. *)
  log : entry list;  (** Newest first. *)
}

let tools (world : World.Pagerduty.t) =
  let open World.Pagerduty in
  let site = "https://app.pagerduty.com" in
  let now () =
    let t = Unix.gmtime (Unix.time ()) in
    Printf.sprintf "%04d-%02d-%02dT%02d:%02d:%02dZ" (t.tm_year + 1900) (t.tm_mon + 1) t.tm_mday t.tm_hour t.tm_min t.tm_sec
  in
  let nullable f = Option.fold ~none:`Null ~some:f in
  let reference kind id summary = `Assoc [ ("id", `String id); ("summary", `String summary); ("type", `String (kind ^ "_reference")) ] in
  let user_name id = Option.fold ~none:id ~some:(fun (user : user) -> user.name) (List.find_opt (fun (user : user) -> user.id = id) world.users) in
  let user_ref id = reference "user" id (user_name id) in
  let team_ref id =
    reference "team" id (Option.fold ~none:id ~some:(fun (team : team) -> team.name) (List.find_opt (fun (team : team) -> team.id = id) world.teams))
  in
  let service_ref id =
    reference "service" id (Option.fold ~none:id ~some:(fun (service : service) -> service.name) (List.find_opt (fun (service : service) -> service.id = id) world.services))
  in
  let listed kind items =
    `Assoc
      [
        ("response", `List items);
        ("response_summary", `String (Printf.sprintf "ListResponseModel<%s>:\n- Returned %d record(s) of type '%s'." kind (List.length items) kind));
      ]
  in
  let strings arguments key =
    match Yojson.Safe.Util.member key arguments with `List items -> Some (List.filter_map Yojson.Safe.Util.to_string_option items) | _ -> None
  in
  let query arguments = match Yojson.Safe.Util.member "query_model" arguments with `Assoc _ as model -> model | _ -> `Assoc [] in
  let mentions text word =
    let text = String.lowercase_ascii text and word = String.lowercase_ascii word in
    let n = String.length word in
    let rec at i = i + n <= String.length text && (String.sub text i n = word || at (i + 1)) in
    n = 0 || at 0
  in
  let capped arguments items = List.filteri (fun i _ -> i < By_fields.number arguments "limit" ~default:100) items in
  let state =
    Hashtbl.of_seq
      (List.to_seq
         (List.map
            (fun (incident : incident) ->
              let notes = List.mapi (fun i (author, time, text) -> (Printf.sprintf "N%s%d" incident.id i, author, time, text)) incident.notes in
              let moved =
                match incident.status with
                | Triggered -> []
                | Acknowledged time -> [ { kind = "acknowledge"; time; agent = incident.assignee; text = "Acknowledged by " ^ user_name incident.assignee } ]
                | Resolved time -> [ { kind = "resolve"; time; agent = incident.assignee; text = "Resolved by " ^ user_name incident.assignee } ]
              in
              let log =
                [
                  { kind = "trigger"; time = incident.created; agent = ""; text = "Triggered through the integration: " ^ incident.title };
                  { kind = "assign"; time = incident.created; agent = ""; text = "Assigned to " ^ user_name incident.assignee ^ " by the escalation policy" };
                  { kind = "notify"; time = incident.created; agent = ""; text = "Notified " ^ user_name incident.assignee ^ " by push and phone" };
                ]
                @ moved
                @ List.map (fun (_, author, time, text) -> { kind = "annotate"; time; agent = author; text }) notes
              in
              ( incident.id,
                {
                  status = incident.status;
                  urgency = incident.urgency;
                  assignee = incident.assignee;
                  level = 1;
                  updated = List.fold_left (fun latest entry -> max latest entry.time) incident.created log;
                  notes;
                  log = List.stable_sort (fun a b -> compare b.time a.time) log;
                } ))
            world.incidents))
  in
  let live (incident : incident) = Hashtbl.find state incident.id in
  let status_name = function Triggered -> "triggered" | Acknowledged _ -> "acknowledged" | Resolved _ -> "resolved" in
  let urgency_name = function High -> "high" | Low -> "low" in
  let incident_json (incident : incident) =
    let now = live incident in
    `Assoc
      [
        ("id", `String incident.id);
        ("summary", `String (Printf.sprintf "[#%d] %s" incident.number incident.title));
        ("incident_number", `Int incident.number);
        ("status", `String (status_name now.status));
        ("title", `String incident.title);
        ("created_at", `String incident.created);
        ("updated_at", `String now.updated);
        ("resolved_at", match now.status with Resolved time -> `String time | Triggered | Acknowledged _ -> `Null);
        ("service", service_ref incident.service);
        ( "assignments",
          `List
            (match now.status with
            | Resolved _ -> []
            | Triggered | Acknowledged _ -> [ `Assoc [ ("at", `String incident.created); ("assignee", user_ref now.assignee) ] ]) );
        ("priority", nullable (fun name -> reference "priority" ("PRIO" ^ name) name) incident.priority);
        ("type", `String "incident");
      ]
  in
  let found id k =
    Option.fold ~none:(Error (Tool.unknown "incident" (`String id))) ~some:k (List.find_opt (fun (incident : incident) -> incident.id = id) world.incidents)
  in
  let record (incident : incident) kind text change =
    let current = live incident and time = now () in
    Hashtbl.replace state incident.id (change { current with updated = time; log = { kind; time; agent = world.you; text } :: current.log } time)
  in
  let note_json (id, author, time, text) = `Assoc [ ("id", `String id); ("content", `String text); ("created_at", `String time); ("user", user_ref author) ] in
  let user_json (user : user) =
    `Assoc
      [
        ("id", `String user.id);
        ("summary", `String user.name);
        ("name", `String user.name);
        ("email", `String user.email);
        ("role", `String user.role);
        ("teams", `List [ team_ref user.team ]);
        ("time_zone", `String "Europe/Berlin");
        ("job_title", `String user.title);
        ("type", `String "user");
      ]
  in
  let policy_ref id = `Assoc [ ("id", `String id); ("type", `String "escalation_policy_reference") ] in
  let service_json (service : service) =
    `Assoc
      [
        ("id", `String service.id);
        ("name", `String service.name);
        ("description", `String service.about);
        ("escalation_policy", policy_ref service.policy);
        ("teams", `List [ team_ref service.team ]);
        ( "status",
          `String
            (let open_ =
               List.filter_map
                 (fun (incident : incident) -> if incident.service = service.id then Some (live incident).status else None)
                 world.incidents
             in
             if List.exists (fun status -> status = Triggered) open_ then "critical"
             else if List.exists (function Acknowledged _ -> true | Triggered | Resolved _ -> false) open_ then "warning"
             else "active") );
        ("type", `String "service");
      ]
  in
  let schedule_name id = Option.fold ~none:id ~some:(fun (schedule : schedule) -> schedule.name) (List.find_opt (fun (schedule : schedule) -> schedule.id = id) world.schedules) in
  let policy_json (policy : policy) =
    `Assoc
      [
        ("id", `String policy.id);
        ("summary", `String policy.name);
        ("name", `String policy.name);
        ("description", `String policy.about);
        ( "escalation_rules",
          `List
            (List.mapi
               (fun i (rule : rule) ->
                 `Assoc
                   [
                     ("id", `String (Printf.sprintf "%sR%d" policy.id (i + 1)));
                     ("escalation_delay_in_minutes", `Int rule.minutes);
                     ( "targets",
                       `List
                         (List.map
                            (function
                              | Person id -> `Assoc [ ("id", `String id); ("type", `String "user_reference"); ("summary", `String (user_name id)) ]
                              | Rota id -> `Assoc [ ("id", `String id); ("type", `String "schedule_reference"); ("summary", `String (schedule_name id)) ])
                            rule.targets) );
                     ("escalation_rule_assignment_strategy", `Null);
                   ])
               policy.rules) );
        ("num_loops", `Int 2);
        ("on_call_handoff_notifications", `String "if_has_services");
        ("self_url", `Null);
        ("html_url", `String (site ^ "/escalation_policies/" ^ policy.id));
        ( "services",
          `List (List.filter_map (fun (service : service) -> if service.policy = policy.id then Some (service_ref service.id) else None) world.services) );
        ("teams", `List []);
        ("created_at", `Null);
        ("updated_at", `Null);
        ("type", `String "escalation_policy");
      ]
  in
  let oncalls =
    List.concat_map
      (fun (policy : policy) ->
        List.concat
          (List.mapi
             (fun i (rule : rule) ->
               List.filter_map
                 (fun target ->
                   let entry schedule user start finish = Some (policy, i + 1, schedule, user, start, finish) in
                   match target with
                   | Person id -> entry None id None None
                   | Rota id ->
                       Option.bind (List.find_opt (fun (schedule : schedule) -> schedule.id = id) world.schedules) (fun (schedule : schedule) ->
                           Option.bind (List.nth_opt schedule.rota 0) (fun user -> entry (Some schedule) user (Some schedule.since) (Some schedule.handoff))))
                 rule.targets)
             policy.rules))
      world.policies
  in
  [
    {
      By_fields.name = "get_user_data";
      about = "The current user: name, email, role and teams.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Option.to_result ~none:(Tool.unknown "user" (`String world.you)) (Option.map user_json (List.find_opt (fun (user : user) -> user.id = world.you) world.users)));
    };
    {
      name = "list_incidents";
      about = "Incidents, newest first; filter by status, urgency or time.";
      access = Tool.Reads;
      fields =
        [
          By_fields.optional "request_scope" `String "all, assigned (to the current user) or teams.";
          By_fields.optional "statuses" `Strings "triggered, acknowledged, resolved.";
          By_fields.optional "since" `String "ISO 8601 start of the window.";
          By_fields.optional "until" `String "ISO 8601 end of the window.";
          By_fields.optional "urgencies" `Strings "high, low.";
          By_fields.optional "priorities" `Strings "Priority ids.";
          By_fields.optional "limit" `Integer "Maximum incidents.";
        ];
      run =
        (fun arguments ->
          let among key name = Option.fold ~none:true ~some:(List.mem name) (strings arguments key) in
          let keeps (incident : incident) =
            let now = live incident in
            among "statuses" (status_name now.status)
            && among "urgencies" (urgency_name now.urgency)
            && Option.fold ~none:true ~some:(fun since -> incident.created >= since) (By_fields.text arguments "since")
            && Option.fold ~none:true ~some:(fun until -> incident.created <= until) (By_fields.text arguments "until")
            && match By_fields.text arguments "request_scope" with Some "assigned" -> now.assignee = world.you | _ -> true
          in
          Ok (listed "Incident" (List.map incident_json (capped arguments (List.filter keeps world.incidents)))));
    };
    {
      name = "get_incident";
      about = "One incident by id.";
      access = Tool.Reads;
      fields = [ By_fields.required "incident_id" `String "The incident id."; By_fields.optional "query_model" `Object "{include: [...]}." ];
      run = (fun arguments -> Result.bind (By_fields.given arguments "incident_id") (fun id -> found id (fun incident -> Ok (incident_json incident))));
    };
    {
      name = "manage_incidents";
      about = "Acknowledge, resolve, reassign, escalate or change the urgency of incidents.";
      access = Tool.Changes;
      fields =
        [
          By_fields.required "manage_request" `Object
            "{incident_ids: [...], status: acknowledged | resolved, urgency: high | low, assignement: {id: user id}, escalation_level: n}.";
        ];
      run =
        (fun arguments ->
          let open Yojson.Safe.Util in
          let request = member "manage_request" arguments in
          match strings request "incident_ids" with
          | None | Some [] -> Error { Tool.code = "missing_argument"; id = `String "manage_request.incident_ids"; text = "Missing manage_request.incident_ids" }
          | Some ids ->
              let status = to_string_option (member "status" request)
              and urgency = to_string_option (member "urgency" request)
              and assignee = to_string_option (member "id" (match member "assignement" request with `Assoc _ as given -> given | _ -> `Assoc []))
              and level = to_int_option (member "escalation_level" request) in
              let invalid code id = Error { Tool.code; id = `String id; text = code ^ " " ^ id } in
              let checked =
                match (status, urgency, assignee) with
                | Some other, _, _ when other <> "acknowledged" && other <> "resolved" -> invalid "invalid_status" other
                | _, Some other, _ when other <> "high" && other <> "low" -> invalid "invalid_urgency" other
                | _, _, Some id when not (List.exists (fun (user : user) -> user.id = id) world.users) -> Error (Tool.unknown "user" (`String id))
                | _ -> Ok ()
              in
              Result.bind checked (fun () ->
                  Result.map
                    (fun incidents ->
                      List.iter
                        (fun (incident : incident) ->
                          Option.iter
                            (function
                              | "acknowledged" ->
                                  record incident "acknowledge" ("Acknowledged by " ^ user_name world.you) (fun current time -> { current with status = Acknowledged time })
                              | _ -> record incident "resolve" ("Resolved by " ^ user_name world.you) (fun current time -> { current with status = Resolved time }))
                            status;
                          Option.iter
                            (fun name ->
                              record incident "urgency_change" ("Urgency changed to " ^ name) (fun current _ ->
                                  { current with urgency = (if name = "high" then High else Low) }))
                            urgency;
                          Option.iter
                            (fun id -> record incident "assign" ("Reassigned to " ^ user_name id ^ " by " ^ user_name world.you) (fun current _ -> { current with assignee = id }))
                            assignee;
                          Option.iter
                            (fun level ->
                              let service = List.find_opt (fun (service : service) -> service.id = incident.service) world.services in
                              let paged =
                                List.find_map
                                  (fun ((policy : policy), at, _, user, _, _) -> if Some policy.id = Option.map (fun (service : service) -> service.policy) service && at = level then Some user else None)
                                  oncalls
                              in
                              record incident "escalate"
                                (Printf.sprintf "Escalated to level %d%s" level (Option.fold ~none:"" ~some:(fun id -> ": " ^ user_name id) paged))
                                (fun current _ -> { current with level; assignee = Option.value ~default:current.assignee paged }))
                            level)
                        incidents;
                      listed "Incident"
                        (if Option.is_none status && Option.is_none urgency && Option.is_none assignee && Option.is_none level then []
                         else List.map incident_json incidents))
                    (List.fold_right
                       (fun id rest -> Result.bind rest (fun rest -> found id (fun incident -> Ok (incident :: rest))))
                       ids (Ok []))));
    };
    {
      name = "add_note_to_incident";
      about = "Add a note to an incident.";
      access = Tool.Changes;
      fields = [ By_fields.required "incident_id" `String "The incident id."; By_fields.required "note" `String "The note." ];
      run =
        (fun arguments ->
          Result.bind (By_fields.given arguments "incident_id") (fun id ->
              found id (fun incident ->
                  Result.map
                    (fun text ->
                      let note = (Printf.sprintf "N%s%d" incident.id (List.length (live incident).notes), world.you, now (), text) in
                      record incident "annotate" text (fun current _ -> { current with notes = current.notes @ [ note ] });
                      note_json note)
                    (By_fields.given arguments "note"))));
    };
    {
      name = "list_incident_notes";
      about = "The notes of an incident.";
      access = Tool.Reads;
      fields = [ By_fields.required "incident_id" `String "The incident id." ];
      run =
        (fun arguments ->
          Result.bind (By_fields.given arguments "incident_id") (fun id ->
              found id (fun incident -> Ok (listed "IncidentNote" (List.map note_json (live incident).notes)))));
    };
    {
      name = "list_log_entries";
      about = "Log entries across the account, newest first: triggers, notifications, acknowledgements, notes, resolutions.";
      access = Tool.Reads;
      fields = [ By_fields.optional "query_model" `Object "{since, until, limit, offset, is_overview, include, team_ids, time_zone, total}." ];
      run =
        (fun arguments ->
          let model = query arguments in
          let entries =
            List.concat_map
              (fun (incident : incident) ->
                let log = (live incident).log in
                List.mapi (fun i entry -> (incident, List.length log - i, entry)) log)
              world.incidents
          in
          let kept =
            List.filter
              (fun (_, _, entry) ->
                Option.fold ~none:true ~some:(fun since -> entry.time >= since) (By_fields.text model "since")
                && Option.fold ~none:true ~some:(fun until -> entry.time <= until) (By_fields.text model "until"))
              (List.stable_sort (fun (_, _, a) (_, _, b) -> compare b.time a.time) entries)
          in
          Ok
            (listed "LogEntry"
               (List.map
                  (fun ((incident : incident), number, entry) ->
                    let id = Printf.sprintf "L%s%02d" incident.id number in
                    `Assoc
                      [
                        ("id", `String id);
                        ("type", `String (entry.kind ^ "_log_entry"));
                        ("summary", `String entry.text);
                        ("self", `String ("https://api.pagerduty.com/log_entries/" ^ id));
                        ("html_url", `Null);
                        ("created_at", `String entry.time);
                        ( "agent",
                          if entry.agent = "" then `Null
                          else `Assoc [ ("id", `String entry.agent); ("type", `String "user_reference"); ("summary", `String (user_name entry.agent)) ] );
                        ("channel", `Assoc [ ("type", `String (if entry.agent = "" then "auto" else "website")) ]);
                        ("service", service_ref incident.service);
                        ( "incident",
                          `Assoc [ ("id", `String incident.id); ("type", `String "incident_reference"); ("summary", `String (Printf.sprintf "[#%d] %s" incident.number incident.title)) ]
                        );
                        ("teams", `List []);
                      ])
                  (capped model kept))));
    };
    {
      name = "list_oncalls";
      about = "Who is on call, by escalation policy, level and schedule.";
      access = Tool.Reads;
      fields =
        [
          By_fields.optional "time_zone" `String "IANA time zone.";
          By_fields.optional "user_ids" `Strings "Only these users.";
          By_fields.optional "escalation_policy_ids" `Strings "Only these escalation policies.";
          By_fields.optional "schedule_ids" `Strings "Only these schedules.";
          By_fields.optional "service_ids" `Strings "Only the escalation policies of these services.";
          By_fields.optional "since" `String "ISO 8601 start.";
          By_fields.optional "until" `String "ISO 8601 end.";
          By_fields.optional "earliest" `Boolean "Only the earliest on-call of each combination.";
          By_fields.optional "limit" `Integer "Maximum entries.";
        ];
      run =
        (fun arguments ->
          let among key id = Option.fold ~none:true ~some:(List.mem id) (strings arguments key) in
          let of_services =
            Option.map
              (List.filter_map (fun id -> Option.map (fun (service : service) -> service.policy) (List.find_opt (fun (service : service) -> service.id = id) world.services)))
              (strings arguments "service_ids")
          in
          Ok
            (listed "Oncall"
               (List.filter_map
                  (fun ((policy : policy), level, (schedule : schedule option), user, start, finish) ->
                    if
                      among "user_ids" user
                      && among "escalation_policy_ids" policy.id
                      && Option.fold ~none:true ~some:(List.mem policy.id) of_services
                      && Option.fold ~none:true ~some:(fun wanted -> Option.fold ~none:false ~some:(fun (schedule : schedule) -> List.mem schedule.id wanted) schedule) (strings arguments "schedule_ids")
                    then
                      Some
                        (`Assoc
                          [
                            ("escalation_policy", policy_ref policy.id);
                            ("escalation_level", `Int level);
                            ("schedule", nullable (fun (schedule : schedule) -> reference "schedule" schedule.id schedule.name) schedule);
                            ("user", user_ref user);
                            ("start", nullable (fun time -> `String time) start);
                            ("end", nullable (fun time -> `String time) finish);
                          ])
                    else None)
                  (capped arguments oncalls))));
    };
    {
      name = "list_schedules";
      about = "On-call schedules.";
      access = Tool.Reads;
      fields = [ By_fields.required "query_model" `Object "{query, team_ids, user_ids, include, limit}; {} lists all."; By_fields.optional "enrich" `Boolean "Also the kind and time zone." ];
      run =
        (fun arguments ->
          let model = query arguments in
          let kept = capped model (List.filter (fun (schedule : schedule) -> mentions schedule.name (Option.value ~default:"" (By_fields.text model "query"))) world.schedules) in
          Ok
            (`Assoc
               [
                 ( "response",
                   `List
                     (List.map
                        (fun (schedule : schedule) ->
                          `Assoc
                            [
                              ("id", `String schedule.id);
                              ("name", `String schedule.name);
                              ("kind", `String "layer_based");
                              ("time_zone", `String schedule.zone);
                              ("html_url", `String (site ^ "/schedules/" ^ schedule.id));
                              ("summary", `String schedule.name);
                            ])
                        kept) );
                 ("sources", `List [ `Assoc [ ("api", `String "v2"); ("status", `String "ok"); ("count", `Int (List.length kept)); ("more", `Bool false); ("message", `Null) ] ]);
                 ("degraded", `Bool false);
                 ("response_summary", `String (Printf.sprintf "- Returned %d schedule(s): %d layer-based (v2), 0 shift-based (v3)." (List.length kept) (List.length kept)));
               ]));
    };
    {
      name = "get_schedule";
      about = "One schedule with its layers and the users in rotation.";
      access = Tool.Reads;
      fields = [ By_fields.required "schedule_id" `String "The schedule id."; By_fields.optional "kind" (`Choice [ "layer_based"; "shift_based" ]) "The kind of schedule." ];
      run =
        (fun arguments ->
          Result.bind (By_fields.given arguments "schedule_id") (fun id ->
              Option.fold
                ~none:(Error (Tool.unknown "schedule" (`String id)))
                ~some:(fun (schedule : schedule) ->
                  Ok
                    (`Assoc
                       [
                         ("kind", `String "layer_based");
                         ("id", `String schedule.id);
                         ("summary", `String schedule.name);
                         ("name", `String schedule.name);
                         ("description", `String schedule.about);
                         ("time_zone", `String schedule.zone);
                         ("self_url", `Null);
                         ("html_url", `String (site ^ "/schedules/" ^ schedule.id));
                         ("created_at", `Null);
                         ("updated_at", `Null);
                         ("users", `List (List.map user_ref schedule.rota));
                         ("teams", `List []);
                         ( "schedule_layers",
                           `List
                             [
                               `Assoc
                                 [
                                   ("id", `String (schedule.id ^ "L1"));
                                   ("start", `String schedule.since);
                                   ("end", `Null);
                                   ("name", `String "Layer 1");
                                   ("rotation_virtual_start", `String schedule.since);
                                   ("rotation_turn_length_seconds", `Int (schedule.turn * 86400));
                                   ("users", `List (List.map (fun id -> `Assoc [ ("user", user_ref id) ]) schedule.rota));
                                   ("restrictions", `Null);
                                 ];
                             ] );
                         ("type", `String "schedule");
                       ]))
                (List.find_opt (fun (schedule : schedule) -> schedule.id = id) world.schedules)));
    };
    {
      name = "list_services";
      about = "Services, with their escalation policy and team.";
      access = Tool.Reads;
      fields = [ By_fields.optional "query" `String "Part of the name."; By_fields.optional "teams_ids" `Strings "Only these teams."; By_fields.optional "limit" `Integer "Maximum services." ];
      run =
        (fun arguments ->
          Ok
            (listed "Service"
               (List.map service_json
                  (capped arguments
                     (List.filter
                        (fun (service : service) ->
                          mentions service.name (Option.value ~default:"" (By_fields.text arguments "query"))
                          && Option.fold ~none:true ~some:(List.mem service.team) (strings arguments "teams_ids"))
                        world.services)))));
    };
    {
      name = "get_service";
      about = "One service by id.";
      access = Tool.Reads;
      fields = [ By_fields.required "service_id" `String "The service id." ];
      run =
        (fun arguments ->
          Result.bind (By_fields.given arguments "service_id") (fun id ->
              Option.to_result ~none:(Tool.unknown "service" (`String id))
                (Option.map service_json (List.find_opt (fun (service : service) -> service.id = id) world.services))));
    };
    {
      name = "list_users";
      about = "Users of the account.";
      access = Tool.Reads;
      fields = [ By_fields.optional "query" `String "Part of the name or email."; By_fields.optional "teams_ids" `Strings "Only these teams."; By_fields.optional "limit" `Integer "Maximum users." ];
      run =
        (fun arguments ->
          let asked = Option.value ~default:"" (By_fields.text arguments "query") in
          Ok
            (listed "User"
               (List.map user_json
                  (capped arguments
                     (List.filter
                        (fun (user : user) ->
                          (mentions user.name asked || mentions user.email asked) && Option.fold ~none:true ~some:(List.mem user.team) (strings arguments "teams_ids"))
                        world.users)))));
    };
    {
      name = "list_teams";
      about = "Teams of the account.";
      access = Tool.Reads;
      fields = [ By_fields.optional "scope" `String "all or my."; By_fields.optional "query" `String "Part of the name."; By_fields.optional "limit" `Integer "Maximum teams." ];
      run =
        (fun arguments ->
          Ok
            (listed "Team"
               (List.map
                  (fun (team : team) ->
                    `Assoc [ ("id", `String team.id); ("summary", `String team.name); ("name", `String team.name); ("description", `String team.about); ("type", `String "team") ])
                  (capped arguments (List.filter (fun (team : team) -> mentions team.name (Option.value ~default:"" (By_fields.text arguments "query"))) world.teams)))));
    };
    {
      name = "list_escalation_policies";
      about = "Escalation policies with their rules.";
      access = Tool.Reads;
      fields = [ By_fields.optional "query" `String "Part of the name."; By_fields.optional "limit" `Integer "Maximum policies." ];
      run =
        (fun arguments ->
          Ok
            (listed "EscalationPolicy"
               (List.map policy_json
                  (capped arguments (List.filter (fun (policy : policy) -> mentions policy.name (Option.value ~default:"" (By_fields.text arguments "query"))) world.policies)))));
    };
    {
      name = "get_escalation_policy";
      about = "One escalation policy by id.";
      access = Tool.Reads;
      fields = [ By_fields.required "policy_id" `String "The escalation policy id." ];
      run =
        (fun arguments ->
          Result.bind (By_fields.given arguments "policy_id") (fun id ->
              Option.to_result ~none:(Tool.unknown "escalation_policy" (`String id))
                (Option.map policy_json (List.find_opt (fun (policy : policy) -> policy.id = id) world.policies))));
    };
  ]
