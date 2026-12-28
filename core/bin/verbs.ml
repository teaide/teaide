open Lwt.Syntax
open Jsonkit.Primitives

type ending =
  | Done
  | Failed
  | Usage
  | Daemon_unreachable
  | Not_found
  | Refused
  | Goal_failed
  | Needs_person
  | Timed_out
  | Unsupported
  | Ssh_failed
  | Host_key_unknown
  | Binary_mismatch
  | Auth_failed

let code = function
  | Done -> 0
  | Failed -> 1
  | Usage -> 2
  | Daemon_unreachable -> 3
  | Not_found -> 4
  | Refused -> 5
  | Goal_failed -> 6
  | Needs_person -> 7
  | Timed_out -> 8
  | Unsupported -> 9
  | Ssh_failed -> 10
  | Host_key_unknown -> 11
  | Binary_mismatch -> 12
  | Auth_failed -> 13

let text_of json = match json with `String text -> text | `Null -> "" | other -> Yojson.Safe.to_string other

module Read = struct
  open Derived.Lenient

  type code = { code : string option [@option] } [@@deriving of_json]
  type failure = { problem : Derived.Foreign.t option [@option] } [@@deriving of_json]
  type project = {
    id : string option; [@option]
    state : string option; [@option]
    path : string option; [@option]
    url : string option; [@option]
    worktrees : Derived.Foreign.t list option; [@option]
  }
  [@@deriving of_json]
  type opened = { project : Derived.Foreign.t option [@option] } [@@deriving of_json]
  type closed = { project : string option; [@option] was : string option [@option] } [@@deriving of_json]
  type projects = { projects : Derived.Foreign.t list option; [@option] } [@@deriving of_json]
  type goal = { id : string option; [@option] text : string option; [@option] ended : string option; [@option] tokens : int option; [@option] budget : int option [@option] }
  [@@deriving of_json]
  type agent = { id : string option; [@option] state : string option; [@option] task : string option [@option] } [@@deriving of_json]
  type origin = { worktree : string option [@option] } [@@deriving of_json]
  type worktree = {
    changes : Derived.Foreign.t list option; [@option]
    kind : string option; [@option]
    goal : goal option; [@option]
    agent : agent option; [@option]
    relative : string option; [@option]
    branch : string option; [@option]
  }
  [@@deriving of_json]
  type worktrees = { worktrees : Derived.Foreign.t option [@option] } [@@deriving of_json]
  type followed = { goal : string option; [@option] turn : Derived.Foreign.t option [@option] } [@@deriving of_json]
  type changed = { goal : string option; [@option] setting : Derived.Foreign.t option [@option] } [@@deriving of_json]
  type asked = { goal : string option; [@option] decision : string option [@option] } [@@deriving of_json]
  type send = { followed : followed option; [@option] changed : changed option; [@option] asked : asked option [@option] } [@@deriving of_json]
  type started = { goal : string option [@option] } [@@deriving of_json]
  type waited = { outcome : string option; [@option] goal : goal option; [@option] waiting : Derived.Foreign.t option [@option] } [@@deriving of_json]
  type timeline = { events : Derived.Foreign.t list option [@option] } [@@deriving of_json]
  type event = { seq : int option; [@option] time : string option; [@option] kind : string option [@option] } [@@deriving of_json]
  type goals = { goals : goal list option [@option] } [@@deriving of_json]
  type agents = { agents : agent list option [@option] } [@@deriving of_json]
  type session = {
    pinned : bool option; [@option]
    id : string option; [@option]
    kind : string option; [@option]
    standing : string option; [@option]
    title : string option; [@option]
  }
  [@@deriving of_json]
  type sessions = { sessions : session list option [@option] } [@@deriving of_json]
  type rewound = { turn : Derived.Foreign.t option [@option] } [@@deriving of_json]
  type thread = { id : string option; [@option] title : string option; [@option] turns : int option; [@option] origin : origin option [@option] } [@@deriving of_json]
  type threads = { threads : thread list option [@option] } [@@deriving of_json]
  type usage = { tokens : int option; [@option] goals : goal list option [@option] } [@@deriving of_json]
  type host = { id : string option; [@option] state : string option; [@option] installing : Node.Installing.t option [@option] } [@@deriving of_json]
  type connected = { host : Derived.Foreign.t option [@option] } [@@deriving of_json]
  type hosts = { hosts : host list option [@option] } [@@deriving of_json]

  let field read get json = Option.bind (Result.to_option (Derived.read read json)) get
  let foreign = Option.fold ~none:`Null ~some:Derived.Foreign.given
  let text = Option.value ~default:""
  let rows = Option.value ~default:[]
  let number = Option.fold ~none:"" ~some:string_of_int

  let project get json =
    Option.bind
      (field opened_of_json (fun opened -> opened.project) json)
      (fun project -> field project_of_json get (Derived.Foreign.given project))

  let waited json =
    Option.value ~default:{ outcome = None; goal = None; waiting = None } (Result.to_option (Derived.read waited_of_json json))
end

module Reply = struct
  type error = { error : Derived.Foreign.t } [@@deriving to_json]
  type worktrees = { project : string; worktrees : Derived.Foreign.t } [@@deriving to_json]
  type attached = { worktrees : Derived.Foreign.t } [@@deriving to_json]
  type projects = { projects : Derived.Foreign.t list } [@@deriving to_json]
  type result = { project : string; goal : string; outcome : string; ended : string; waiting : Derived.Foreign.t; timeline : Derived.Foreign.t } [@@deriving to_json]
  type remote = { host : Derived.Foreign.t; project : Derived.Foreign.t } [@@deriving to_json]
  type version = { version : string; protocol : int; build : string; platform : string } [@@deriving to_json]

  let error failure = (error_to_json { error = Derived.Foreign.taken failure } :> Yojson.Safe.t)
end

module Arguments = struct
  type text = { text : string } [@@deriving to_json]
  type wait = { goal : string; seconds : int } [@@deriving to_json]
  type timeline = { id : string } [@@deriving to_json]
  type message = { agent : string option; [@option] [@drop_default] goal : string option; [@option] [@drop_default] text : string; keep : string } [@@deriving to_json]
  type sessions = { query : string option [@option] [@drop_default] } [@@deriving to_json]
  type recipient = { agent : string option; [@option] [@drop_default] goal : string option; [@option] [@drop_default] } [@@deriving to_json]
  type threads = { worktree : string option; [@option] [@drop_default] branch : string option; [@option] [@drop_default] } [@@deriving to_json]
  type thread = { thread : string } [@@deriving to_json]

  let empty = (Derived.Empty.to_json Derived.Empty.Empty :> Yojson.Safe.t)
  let timeline id = (timeline_to_json { id } :> Yojson.Safe.t)
  let wait goal seconds = (wait_to_json { goal; seconds } :> Yojson.Safe.t)
end

let ending_of failure =
  match Node.Fault.code failure with
  | Some (Daemon_unreachable | No_daemon) -> Daemon_unreachable
  | Some (Unknown_project | Unknown_host | Folder_missing | Not_a_directory) -> Not_found
  | Some Tool_refused -> (
      let problem = Read.foreign (Read.field Read.failure_of_json (fun failure -> failure.problem) failure) in
      let inner =
        match Protocol.problem_parsed problem with
        | Ok (Tool_failed { report; _ }) -> (
            match Yojson.Safe.from_string report with
            | `List [ `String _; (`String code | `List (`String code :: _)) ] -> code
            | json -> Option.value ~default:"tool_failed" (Read.field Read.code_of_json (fun code -> code.code) json)
            | exception Yojson.Json_error _ -> "tool_failed")
        | Ok problem -> Protocol.problem_name problem
        | Error (`Protocol _) -> Read.text (Read.field Read.code_of_json (fun code -> code.code) problem)
      in
      match inner with
      | "unknown_goal" | "unknown_schedule" | "goal_not_running" | "agent_not_running" | "decision_not_found" | "consent_not_found" -> Not_found
      | "unknown_call" | "tool_unknown" | "integration_unknown" -> Unsupported
      | _ -> Refused)
  | Some (Ssh_failed | Host_unreachable | Core_unreachable | Core_closed) -> Ssh_failed
  | Some (Host_key_unknown | Host_key_changed) -> Host_key_unknown
  | Some (Binary_mismatch | Install_failed | Download_failed | Checksum_mismatch | Build_incomplete) -> Binary_mismatch
  | Some Auth_failed -> Auth_failed
  | Some (Missing_argument | Bad_request) -> Usage
  | Some
      ( Bad_id | Bad_value | Bad_user | Bad_host | Bad_port | Bad_path | Unbracketed_ipv6 | Build_unreadable | Bundle_failed | Core_failed | Core_refused
      | Daemon_failed | Disconnected | Extra_argument | Failed | Host_offline | Missing_value | Target_empty | Unknown_flag | Unknown_verb
      | Already_a_repository | Bad_jump | Bad_target | Clone_failed | Command_failed | Core_late | Folder_not_empty | Git_failed | Name_taken | No_project
      | Not_a_branch | Not_a_folder | Not_a_name | Only_agents_ask | Only_agents_branch | Only_agents_diff | Only_agents_groom | Only_agents_model | Only_agents_move | Only_agents_plan | Only_agents_unbranch | Only_agents_work | Only_agents_review | Not_a_pull
      | Outside_search_roots | Project_access_declined | Scratch_command | Unknown_machine | Unsafe_remote_home )
  | None ->
      Failed

let run (command : Node.Cli.t) =
  let home = Node.Home.resolve () in
  let socket = Node.Home.socket home and executable = Sys.executable_name in
  let ask ?host request = Node.Client.request ~socket ?host request in
  let print json = print_endline (Yojson.Safe.pretty_to_string json) in
  let fail (output : Node.Cli.output) failure =
    (match output with
    | Json -> print (Reply.error failure)
    | Text -> prerr_endline ("teaide: " ^ Option.fold ~none:"failed" ~some:(fun (fault : Node.Fault.t) -> fault.code) (Node.Fault.read failure) ^ ": " ^ Yojson.Safe.to_string failure));
    Lwt.return (ending_of failure)
  in
  let started output k =
    let* up = Node.Daemon.start home ~executable in
    match up with Ok _ -> k () | Error failure -> fail output failure
  in
  let numbered prefix text =
    if String.length text > 1 && text.[0] = prefix && String.for_all (function '0' .. '9' -> true | _ -> false) (String.sub text 1 (String.length text - 1)) then Some text
    else None
  in
  let absolute folder = if Filename.is_relative folder then Filename.concat (Sys.getcwd ()) folder else folder in
  let project_of output (scope : Node.Cli.scope) k =
    match (Option.bind scope.project (numbered 'p'), scope.host, scope.project) with
    | Some id, _, _ -> k id
    | None, None, given -> (
        let* opened = ask (Open { folder = absolute (Option.value given ~default:(Sys.getcwd ())) }) in
        match opened with Ok json -> k (Read.text (Read.project (fun project -> project.id) json)) | Error failure -> fail output failure)
    | None, Some host, Some folder -> (
        let* opened = ask ~host (Open { folder }) in
        match opened with Ok json -> k (Read.text (Read.project (fun project -> project.id) json)) | Error failure -> fail output failure)
    | None, Some _, None -> fail output (Node.Fault.json { (Node.Fault.coded Missing_argument) with argument = Some "--project, the project's id or folder on that host" })
  in
  let call output (scope : Node.Cli.scope) integration tool arguments k =
    project_of output scope (fun project ->
        let* answered = ask ?host:scope.host (Call { project; integration; tool; arguments }) in
        match answered with Ok result -> k project result | Error failure -> fail output failure)
  in
  let shown (output : Node.Cli.output) json lines =
    (match output with Json -> print json | Text -> List.iter print_endline (lines json));
    Lwt.return Done
  in
  let event_line event =
    let json = Derived.Foreign.given event in
    let fields =
      match Derived.Foreign.read (Derived.Keyed.of_json Derived.Foreign.of_json) event with
      | Error _ -> []
      | Ok (Derived.Keyed.Keyed fields) ->
          List.filter_map
            (fun (key, value) ->
              if List.mem key [ "seq"; "time"; "kind" ] then None
              else Some (key ^ "=" ^ Integration.Hub.clipped (text_of (Derived.Foreign.given value)) 80))
            fields
    in
    let meta = Option.value ~default:{ Read.seq = None; time = None; kind = None } (Result.to_option (Derived.read Read.event_of_json json)) in
    Printf.sprintf "#%s %s %-18s %s" (Read.number meta.seq) (Read.text meta.time) (Read.text meta.kind) (String.concat " " fields)
  in
  let worktree_lines json =
    let open Read in
    match Derived.Foreign.read worktree_of_json json with
    | Error _ -> [ Printf.sprintf "    %-28s %-22s %s, %d changes" "." "" "" 0 ]
    | Ok worktree ->
        let changes = List.length (rows worktree.changes) in
        let goal get = text (Option.bind worktree.goal get) and agent get = text (Option.bind worktree.agent get) in
        let label =
          match worktree.kind with
          | Some "goal" -> Printf.sprintf "goal %s: %s (%s)" (goal (fun goal -> goal.id)) (goal (fun goal -> goal.text))
                (match goal (fun goal -> goal.ended) with "" -> "running" | ended -> ended)
          | Some "agent" -> Printf.sprintf "agent %s: %s (%s)" (agent (fun agent -> agent.id)) (agent (fun agent -> agent.task)) (agent (fun agent -> agent.state))
          | kind -> text kind
        in
        [ Printf.sprintf "    %-28s %-22s %s, %d changes" (match text worktree.relative with "" -> "." | relative -> relative) (text worktree.branch) label changes ]
  in
  let sent told =
    match Derived.read Read.send_of_json told with
    | Ok { followed = Some followed; _ } -> [ Printf.sprintf "%s goes on: turn %s" (Read.text followed.goal) (text_of (Read.foreign followed.turn)) ]
    | Ok { changed = Some changed; _ } -> [ Printf.sprintf "%s now runs with %s" (Read.text changed.goal) (Yojson.Safe.to_string (Read.foreign changed.setting)) ]
    | Ok { asked = Some asked; _ } ->
        let decision = Read.text asked.decision in
        [ Printf.sprintf "%s waits for your yes (%s); teaide send %s Allow" (Read.text asked.goal) decision decision ]
    | Ok _ | Error _ -> [ Yojson.Safe.to_string told ]
  in
  let project_line (project : Read.project) =
    Printf.sprintf "%-4s %-9s %s  %s" (Read.text project.id) (Read.text project.state) (Read.text project.path) (Read.text project.url)
  in
  match command with
  | Help ->
      print_endline Node.Cli.usage;
      Lwt.return Done
  | Core _ | New_app _ | App _ | Cloud _ | Bring _ | Mcp _ -> Lwt.return Usage
  | Evidence_export { project; period; filters; format; out } ->
      Lwt.return
        (match
           Result.bind (Evidence.Export.pack ~project:(absolute project) ~now:(Unix.gettimeofday ()) (Period period) filters) (fun pack ->
               Result.map (fun () -> pack) (Evidence.Export.file out (Evidence.Export.text format pack)))
         with
        | Error (`Export error) ->
            prerr_endline ("teaide: " ^ Evidence.Export.explained error);
            Failed
        | Ok pack ->
            Printf.printf "%s: %d changes, %d with independent approval, %d exceptions; chain head %s\n" out pack.summary.changes pack.summary.independent
              (List.length pack.summary.exceptions) pack.head;
            Done)
  | Evidence_verify { pack; project } ->
      Lwt.return
        (match In_channel.with_open_bin pack In_channel.input_all with
        | exception Sys_error report ->
            prerr_endline ("teaide: " ^ report);
            Failed
        | text -> (
            match
              Option.fold
                ~none:(match Yojson.Safe.from_string text with exception Yojson.Json_error _ -> None | json -> Some json)
                ~some:Option.some (Evidence.Report.embedded text)
            with
            | None ->
                prerr_endline ("teaide: " ^ pack ^ " holds no evidence pack");
                Failed
            | Some json -> (
                match Option.fold ~none:(Evidence.Pack.folder json) ~some:(fun folder -> Some (absolute folder)) project with
                | None ->
                    prerr_endline "teaide: the pack names no project; give --project";
                    Failed
                | Some folder -> (
                    match Result.bind (Evidence.Journal.read (Evidence.Journal.path ~project:folder)) (Evidence.Pack.verify json) with
                    | Ok verified ->
                        Printf.printf "verified: %d changes, %d cited journal events, chain head %s\n" verified.changes verified.cited verified.head;
                        Done
                    | Error (`Journal error) ->
                        prerr_endline ("teaide: " ^ Evidence.Journal.explained error);
                        Failed
                    | Error (`Verify failures) ->
                        List.iter (fun failure -> prerr_endline ("not verified: " ^ Evidence.Pack.explained failure)) failures;
                        Failed))))
  | Daemon Start -> started Text (fun () -> Lwt.map (fun status -> print status; Done) (Lwt.map (Result.value ~default:`Null) (ask Status)))
  | Daemon (Stop cores) -> (
      let* answered = ask (Stop cores) in
      let pause = Duration.of_ms 50 in
      let rec gone () = Lwt.bind (ask Status) (function Error _ -> Lwt.return_unit | Ok _ -> Lwt.bind (Duration.sleep pause) gone) in
      let* () = Duration.timeout (Duration.of_seconds 15.) ~late:() (gone ()) in
      match answered with Ok json -> shown Text json (fun _ -> [ "the daemon stopped" ]) | Error failure -> fail Text failure)
  | Daemon Status -> (
      let* answered = ask Status in
      match answered with Ok json -> shown Json json (fun _ -> []) | Error failure -> fail Json failure)
  | Daemon Run -> Lwt.map (fun () -> Done) (Node.Daemon.run home ~executable)
  | Daemon Attach -> Lwt.map (fun () -> Done) (Node.Daemon.attach home ~executable)
  | Open { folder; host; output } ->
      started output (fun () ->
          let folder = match host with None -> absolute (Option.value folder ~default:(Sys.getcwd ())) | Some _ -> Option.value folder ~default:"." in
          let* opened = ask ?host (Open { folder }) in
          match opened with
          | Ok json -> shown output json (fun json -> [ Read.text (Read.project (fun project -> project.url) json) ])
          | Error failure -> fail output failure)
  | Close { project; host } -> (
      let project = match (numbered 'p' project, host) with Some id, _ -> id | None, Some _ -> project | None, None -> absolute project in
      let* closed = ask ?host (Close { project }) in
      match closed with Ok json -> shown Text json (fun json -> [ Read.text (Read.field Read.closed_of_json (fun closed -> closed.project) json) ^ " " ^ Read.text (Read.field Read.closed_of_json (fun closed -> closed.was) json) ]) | Error failure -> fail Text failure)
  | Ls { scope; output } ->
      started output (fun () ->
          let worktrees project =
            Lwt.map
              (function Ok json -> Read.foreign (Read.field Read.worktrees_of_json (fun listed -> listed.worktrees) json) | Error failure -> Reply.error failure)
              (ask ?host:scope.host (Call { project; integration = "node"; tool = "worktrees"; arguments = Arguments.empty }))
          in
          let worktree_rows json =
            match json with `List items -> List.map Derived.Foreign.taken items | _ -> []
          in
          match scope.project with
          | Some _ ->
              project_of output scope (fun project ->
                  Lwt.bind (worktrees project) (fun listed ->
                      shown output (Reply.worktrees_to_json { project; worktrees = Derived.Foreign.taken listed } :> Yojson.Safe.t)
                        (fun _ -> List.concat_map worktree_lines (worktree_rows listed))))
          | None -> (
              let* listed = ask ?host:scope.host Projects in
              match listed with
              | Error failure -> fail output failure
              | Ok json ->
                  let* projects =
                    Lwt_list.map_p
                      (fun raw ->
                        match Derived.Foreign.read Read.project_of_json raw with
                        | Ok { state = Some "running"; id; _ } ->
                            Lwt.map
                              (fun listed -> Derived.Foreign.taken (Derived.merged ~own:[] (Reply.attached_to_json { worktrees = Derived.Foreign.taken listed }) (Derived.Foreign.given raw)))
                              (worktrees (Read.text id))
                        | Ok _ | Error _ -> Lwt.return raw)
                      (Read.rows (Read.field Read.projects_of_json (fun listed -> listed.projects) json))
                  in
                  shown output (Reply.projects_to_json { projects } :> Yojson.Safe.t) (fun _ ->
                      match projects with
                      | [] -> [ "no projects are open; teaide open FOLDER opens one" ]
                      | _ -> List.concat_map
                               (fun raw ->
                                 match Derived.Foreign.read Read.project_of_json raw with
                                 | Ok project -> project_line project :: List.concat_map worktree_lines (Read.rows project.worktrees)
                                 | Error _ -> [])
                               projects)))
  | Run { goal; scope; timeout; person; output = _ } ->
      started Json (fun () ->
          call Json scope "agents" "start_goal" (Arguments.text_to_json { text = goal } :> Yojson.Safe.t) (fun project begun ->
              let id = Read.text (Read.field Read.started_of_json (fun started -> started.goal) begun) in
              let deadline = Option.map (fun seconds -> Unix.gettimeofday () +. float_of_int seconds) timeout in
              let late () = Option.fold ~none:`On_time ~some:(fun deadline -> if Unix.gettimeofday () > deadline then `Late else `On_time) deadline in
              let rec watch () =
                let seconds = Option.fold ~none:60 ~some:(fun deadline -> max 1 (min 60 (int_of_float (deadline -. Unix.gettimeofday ())))) deadline in
                let* waited = ask ?host:scope.host (Call { project; integration = "agents"; tool = "wait"; arguments = Arguments.wait id seconds }) in
                match waited with
                | Error failure -> Lwt.return_error failure
                | Ok json -> (
                    match (Read.text (Read.waited json).outcome, person, late ()) with
                    | "ended", _, _ -> Lwt.return_ok (`Ended, json)
                    | "needs_you", Give_up, _ -> Lwt.return_ok (`Needs_person, json)
                    | _, _, `Late -> Lwt.return_ok (`Late, json)
                    | "needs_you", Keep_waiting, `On_time ->
                        let* () = Lwt_unix.sleep 1. in
                        watch ()
                    | _, _, `On_time -> watch ())
              in
              let* settled = watch () in
              match settled with
              | Error failure -> fail Json failure
              | Ok (how, waited) ->
                  let* told = ask ?host:scope.host (Call { project; integration = "agents"; tool = "timeline"; arguments = Arguments.timeline id }) in
                  let waited = Read.waited waited in
                  let ended = Read.text (Option.bind waited.goal (fun goal -> goal.ended)) in
                  let timeline =
                    match told with
                    | Ok json ->
                        (match Read.field Read.timeline_of_json (fun timeline -> timeline.events) json with
                        | Some events -> `List (List.map Derived.Foreign.given events)
                        | None -> `Null)
                    | Error failure -> Reply.error failure
                  in
                  print
                    (Reply.result_to_json
                       { project; goal = id; outcome = (match how with `Ended -> "ended" | `Needs_person -> "needs_person" | `Late -> "timed_out");
                         ended; waiting = Derived.Foreign.taken (Read.foreign waited.waiting); timeline = Derived.Foreign.taken timeline }
                     :> Yojson.Safe.t);
                  Lwt.return (match (how, ended) with `Ended, "done" -> Done | `Ended, _ -> Goal_failed | `Needs_person, _ -> Needs_person | `Late, _ -> Timed_out)))
  | Logs { item; scope; output } ->
      started output (fun () ->
          let id = match item with Goal id | Agent id -> id in
          call output scope "agents" "timeline" (Arguments.timeline id) (fun _ told -> shown output told (fun told -> List.map event_line (Read.rows (Read.field Read.timeline_of_json (fun timeline -> timeline.events) told)))))
  | Attach { item; scope; output } ->
      started output (fun () ->
          project_of output scope (fun project ->
              let tool name arguments = ask ?host:scope.host (Call { project; integration = "agents"; tool = name; arguments }) in
              let id = match item with Goal id | Agent id -> id in
              let rec follow last =
                let* told = tool "timeline" (Arguments.timeline id) in
                match told with
                | Error failure -> fail output failure
                | Ok json -> (
                    let fresh =
                      List.filter_map
                        (fun event ->
                          match Derived.Foreign.read Read.event_of_json event with
                          | Ok { seq = Some seq; _ } when seq > last -> Some (seq, event)
                          | Ok _ | Error _ -> None)
                        (Read.rows (Read.field Read.timeline_of_json (fun timeline -> timeline.events) json))
                    in
                    List.iter
                      (fun (_, event) -> match output with Json -> print_endline (Yojson.Safe.to_string (Derived.Foreign.given event)) | Text -> print_endline (event_line event))
                      fresh;
                    let last = List.fold_left (fun last (seq, _) -> max last seq) last fresh in
                    let* finished =
                      match item with
                      | Goal goal ->
                          Lwt.map
                            (function Ok json -> List.find_map (fun (row : Read.goal) -> if row.id = Some goal && Read.text row.ended <> "" then Some () else None) (Read.rows (Read.field Read.goals_of_json (fun listed -> listed.goals) json)) | Error _ -> None)
                            (tool "goals" Arguments.empty)
                      | Agent agent ->
                          Lwt.map
                            (function
                              | Ok json ->
                                  List.find_map
                                    (fun (row : Read.agent) -> match (row.id, row.state) with Some found, Some ("done" | "failed" | "stopped") when found = agent -> Some () | _ -> None)
                                    (Read.rows (Read.field Read.agents_of_json (fun listed -> listed.agents) json))
                              | Error _ -> None)
                            (tool "agents" Arguments.empty)
                    in
                    match finished with
                    | Some () -> Lwt.return Done
                    | None ->
                        let* () = Lwt_unix.sleep 1. in
                        follow last)
              in
              follow 0))
  | Send { recipient; text; scope } ->
      started Text (fun () ->
          match recipient with
          | To_question question ->
              project_of Text scope (fun project ->
                  let* sent =
                    ask ?host:scope.host
                      (Command { project; command = Protocol.command_to_json (Protocol.Decision_answer { decision = Protocol.Decision_id question; choice = text }) })
                  in
                  match sent with Ok _ -> shown Text `Null (fun _ -> [ "answered " ^ question ]) | Error failure -> fail Text failure)
          | To_agent agent -> call Text scope "agents" "send" (Arguments.message_to_json { agent = Some agent; goal = None; text; keep = "here" } :> Yojson.Safe.t) (fun _ told -> shown Text told sent)
          | To_goal goal -> call Text scope "agents" "send" (Arguments.message_to_json { agent = None; goal = Some goal; text; keep = "here" } :> Yojson.Safe.t) (fun _ told -> shown Text told sent))
  | Sessions { query; scope; output } ->
      started output (fun () ->
          call output scope "agents" "sessions" (Arguments.sessions_to_json { query } :> Yojson.Safe.t) (fun _ listed ->
              shown output listed (fun listed ->
                  match Read.rows (Read.field Read.sessions_of_json (fun listed -> listed.sessions) listed) with
                  | [] -> [ "no sessions yet; teaide run GOAL starts one" ]
                  | rows ->
                      List.map
                        (fun (row : Read.session) ->
                          Printf.sprintf "%s %-26s %-9s %-10s %s"
                            (match row.pinned with Some true -> "*" | _ -> " ")
                            (Read.text row.id) (Read.text row.kind) (Read.text row.standing) (Read.text row.title))
                        rows)))
  | Rewind { goal; scope } ->
      started Text (fun () ->
          call Text scope "agents" "rewind" (Arguments.recipient_to_json { agent = None; goal = Some goal } :> Yojson.Safe.t) (fun _ rewound ->
              shown Text rewound (fun rewound -> [ Printf.sprintf "rewound %s: turn %s is taken back" goal (text_of (Read.foreign (Read.field Read.rewound_of_json (fun rewound -> rewound.turn) rewound))) ])))
  | Wait { goal; scope; timeout; output } ->
      started output (fun () ->
          project_of output scope (fun project ->
              let deadline = Unix.gettimeofday () +. float_of_int (Option.value ~default:3600 timeout) in
              let rec watch () =
                let seconds = max 1 (min 60 (int_of_float (deadline -. Unix.gettimeofday ()))) in
                let* waited = ask ?host:scope.host (Call { project; integration = "agents"; tool = "wait"; arguments = Arguments.wait goal seconds }) in
                match waited with
                | Error failure -> fail output failure
                | Ok json -> (
                    let line = [ goal ^ " " ^ Read.text (Read.waited json).outcome ] in
                    match Read.text (Read.waited json).outcome with
                    | "ended" -> Lwt.map (fun _ -> match Read.text (Option.bind (Read.waited json).goal (fun goal -> goal.ended)) with "done" -> Done | _ -> Goal_failed) (shown output json (fun _ -> line))
                    | "needs_you" -> Lwt.map (fun _ -> Needs_person) (shown output json (fun _ -> line))
                    | _ when Unix.gettimeofday () >= deadline -> Lwt.map (fun _ -> Timed_out) (shown output json (fun _ -> line))
                    | _ -> watch ())
              in
              watch ()))
  | Stop { item; scope } ->
      started Text (fun () ->
          let tool, arguments, id =
            match item with
            | Goal id -> ("stop_goal", { Arguments.agent = None; goal = Some id }, id)
            | Agent id -> ("stop_agent", { Arguments.agent = Some id; goal = None }, id)
          in
          call Text scope "agents" tool (Arguments.recipient_to_json arguments :> Yojson.Safe.t) (fun _ stopped -> shown Text stopped (fun _ -> [ "stopped " ^ id ])))
  | Permit { consent; grant; scope } ->
      started Text (fun () ->
          project_of Text scope (fun project ->
              let key = Protocol.Consent_id consent in
              let given, command =
                match grant with
                | Grant_revoked -> ("revoke", Protocol.Consent_revoke { consent = key })
                | Once -> ("once", Protocol.Consent_answer { consent = key; grant = "once" })
                | Always -> ("always", Protocol.Consent_answer { consent = key; grant = "always" })
                | Deny -> ("deny", Protocol.Consent_answer { consent = key; grant = "deny" })
              in
              let* sent = ask ?host:scope.host (Command { project; command = Protocol.command_to_json command }) in
              match sent with Ok _ -> shown Text `Null (fun _ -> [ consent ^ " " ^ given ]) | Error failure -> fail Text failure))
  | Threads { worktree; branch; scope; output } ->
      started output (fun () ->
          call output scope "agents" "threads"
            (Arguments.threads_to_json { worktree; branch } :> Yojson.Safe.t)
            (fun _ threads ->
              shown output threads (fun threads ->
                  match Read.rows (Read.field Read.threads_of_json (fun listed -> listed.threads) threads) with
                  | [] -> [ "no threads here" ]
                  | rows ->
                      List.map
                        (fun (row : Read.thread) ->
                          Printf.sprintf "%s  %-40s %s turns  started on %s" (Read.text row.id) (Read.text row.title) (Read.number row.turns)
                            (Read.text (Option.bind row.origin (fun origin -> origin.worktree))))
                        rows)))
  | Thread { thread; scope; output } ->
      started output (fun () -> call output scope "agents" "thread" (Arguments.thread_to_json { thread } :> Yojson.Safe.t) (fun _ found -> shown output found (fun found -> [ Yojson.Safe.pretty_to_string found ])))
  | Usage { scope; output } ->
      started output (fun () ->
          call output scope "agents" "usage" Arguments.empty (fun _ spent ->
              shown output spent (fun spent ->
                  let usage = Option.value ~default:{ Read.tokens = None; goals = None } (Result.to_option (Derived.read Read.usage_of_json spent)) in
                  Printf.sprintf "%s tokens" (Read.number usage.tokens)
                  :: List.map (fun (goal : Read.goal) -> Printf.sprintf "  %-5s %8s / %-8s %s" (Read.text goal.id) (Read.number goal.tokens) (Read.number goal.budget) (Read.text goal.text))
                       (Read.rows usage.goals))))
  | Remote { remote; output } ->
      started output (fun () ->
          let key = Node.Target.key remote.target in
          let rec told last =
            let* () = Duration.sleep (Duration.of_ms 300) in
            let* listed = ask Hosts in
            let now =
              Option.bind
                (List.find_opt (fun (host : Read.host) -> Option.equal String.equal host.id (Some key))
                   (Read.rows (Option.bind (Result.to_option listed) (Read.field Read.hosts_of_json (fun listed -> listed.hosts)))))
                (fun host -> host.installing)
            in
            Option.iter (fun installing -> prerr_endline ("teaide: " ^ Node.Installing.said ~host:(Node.Target.host_text remote.target) installing))
              (match (now, last) with Some now, Some last when Node.Installing.equal now last -> None | now, _ -> now);
            told now
          in
          let* connected = Lwt.pick [ ask (Connect remote); told None ] in
          match (connected, remote.target.path) with
          | Error failure, _ -> fail output failure
          | Ok json, None -> shown output json (fun json -> [ "connected to " ^ Read.text (Option.bind (Read.field Read.connected_of_json (fun connected -> connected.host) json) (fun host -> Read.field Read.host_of_json (fun host -> host.id) (Derived.Foreign.given host))) ])
          | Ok json, Some folder -> (
              let host = Node.Target.key remote.target in
              let* opened = ask ~host (Open { folder }) in
              match opened with
              | Ok project ->
                  let host_json = Read.field Read.connected_of_json (fun connected -> connected.host) json in
                  let project_json = Read.field Read.opened_of_json (fun opened -> opened.project) project in
                  let given = Option.value ~default:(Derived.Foreign.of_json `Null) in
                  shown output (Reply.remote_to_json { host = given host_json; project = given project_json } :> Yojson.Safe.t) (fun _ ->
                      [ "connected to " ^ host; Read.text (Read.project (fun project -> project.url) project) ])
              | Error failure -> fail output failure))
  | Hosts output ->
      started output (fun () ->
          let* listed = ask Hosts in
          match listed with
          | Ok json ->
              shown output json (fun json ->
                  match Read.rows (Read.field Read.hosts_of_json (fun listed -> listed.hosts) json) with
                  | [] -> [ "no hosts; teaide remote user@host connects one" ]
                  | hosts -> List.map (fun (host : Read.host) -> Printf.sprintf "%-32s %s" (Read.text host.id) (Read.text host.state)) hosts)
          | Error failure -> fail output failure)
  | Disconnect { host } -> (
      let* dropped = ask (Disconnect { host }) in
      match dropped with Ok json -> shown Text json (fun _ -> [ "disconnected " ^ host ]) | Error failure -> fail Text failure)
  | Version output -> (
      match Node.Bundle.local ~executable with
      | Ok bundle ->
          let platform = Result.fold ~ok:Node.Platform.to_string ~error:(fun (`Platform error) -> Node.Platform.explained error) (Node.Platform.local ()) in
          shown output
            (Reply.version_to_json { version = Node.Version.number; protocol = Node.Control.version; build = bundle.build; platform } :> Yojson.Safe.t)
            (fun _ -> [ Printf.sprintf "teaide %s, build %s, protocol %d, %s" Node.Version.number (String.sub bundle.build 0 12) Node.Control.version platform ])
      | Error (`Bundle error) -> fail output (Node.Bundle.json_of_error error))
  | Bundle { out } -> (
      match Node.Bundle.local ~executable with
      | Error (`Bundle error) -> fail Text (Node.Bundle.json_of_error error)
      | Ok bundle -> (
          let stage = Node.Bundle.stage bundle in
          let status = Sys.command (Printf.sprintf "COPYFILE_DISABLE=1 tar -c -h -f %s -C %s ." (Filename.quote (absolute out)) (Filename.quote stage)) in
          ignore (Sys.command ("rm -rf " ^ Filename.quote stage));
          match status with
          | 0 -> shown Text `Null (fun _ -> [ Printf.sprintf "%s: build %s for %s" out bundle.build (Result.fold ~ok:Node.Platform.to_string ~error:(fun (`Platform error) -> Node.Platform.explained error) (Node.Platform.local ())) ])
          | _ -> fail Text (Node.Fault.json { (Node.Fault.coded Bundle_failed) with file = Some out })))
