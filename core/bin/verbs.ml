open Lwt.Syntax
open Yojson.Safe.Util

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
let items json = match json with `List items -> items | _ -> []

let ending_of failure =
  match Node.Fault.code failure with
  | "daemon_unreachable" | "no_daemon" -> Daemon_unreachable
  | "unknown_project" | "unknown_host" | "folder_missing" | "not_a_directory" -> Not_found
  | "tool_refused" -> (
      let problem = member "problem" failure in
      let inner =
        match Protocol.problem_parsed problem with
        | Ok (Tool_failed { report; _ }) -> (
            match Yojson.Safe.from_string report with
            | `Assoc fields -> ( match List.assoc_opt "code" fields with Some (`String code) -> code | Some _ | None -> "tool_failed")
            | `List [ `String _; (`String code | `List (`String code :: _)) ] -> code
            | _ | (exception Yojson.Json_error _) -> "tool_failed")
        | Ok problem -> Protocol.problem_name problem
        | Error (`Protocol _) -> text_of (member "code" problem)
      in
      match inner with
      | "unknown_goal" | "unknown_schedule" | "goal_not_running" | "agent_not_running" | "decision_not_found" | "consent_not_found" -> Not_found
      | "unknown_call" | "tool_unknown" | "integration_unknown" -> Unsupported
      | _ -> Refused)
  | "ssh_failed" | "host_unreachable" | "core_unreachable" | "core_closed" -> Ssh_failed
  | "host_key_unknown" | "host_key_changed" -> Host_key_unknown
  | "binary_mismatch" | "install_failed" | "checksum_mismatch" | "build_incomplete" -> Binary_mismatch
  | "auth_failed" -> Auth_failed
  | "missing_argument" | "bad_request" -> Usage
  | _ -> Failed

let run (command : Node.Cli.t) =
  let home = Node.Home.resolve () in
  let socket = Node.Home.socket home and executable = Sys.executable_name in
  let ask ?host request = Node.Client.request ~socket ?host request in
  let print json = print_endline (Yojson.Safe.pretty_to_string json) in
  let fail (output : Node.Cli.output) failure =
    (match output with
    | Json -> print (`Assoc [ ("error", failure) ])
    | Text -> prerr_endline ("teaide: " ^ Node.Fault.code failure ^ ": " ^ Yojson.Safe.to_string failure));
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
        match opened with Ok json -> k (text_of (member "project" json |> member "id")) | Error failure -> fail output failure)
    | None, Some host, Some folder -> (
        let* opened = ask ~host (Open { folder }) in
        match opened with Ok json -> k (text_of (member "project" json |> member "id")) | Error failure -> fail output failure)
    | None, Some _, None -> fail output (Node.Fault.json { (Node.Fault.coded "missing_argument") with argument = Some "--project, the project's id or folder on that host" })
  in
  let call output (scope : Node.Cli.scope) integration tool arguments k =
    project_of output scope (fun project ->
        let* answered = ask ?host:scope.host (Call { project; integration; tool; arguments = `Assoc arguments }) in
        match answered with Ok result -> k project result | Error failure -> fail output failure)
  in
  let shown (output : Node.Cli.output) json lines =
    (match output with Json -> print json | Text -> List.iter print_endline (lines json));
    Lwt.return Done
  in
  let event_line event =
    let fields =
      List.filter_map
        (fun (key, value) -> if List.mem key [ "seq"; "time"; "kind" ] then None else Some (key ^ "=" ^ Integration.Hub.clipped (text_of value) 80))
        (match event with `Assoc fields -> fields | _ -> [])
    in
    Printf.sprintf "#%s %s %-18s %s" (text_of (member "seq" event)) (text_of (member "time" event)) (text_of (member "kind" event)) (String.concat " " fields)
  in
  let worktree_lines worktree =
    let changes = List.length (items (member "changes" worktree)) in
    let label =
      match text_of (member "kind" worktree) with
      | "goal" -> Printf.sprintf "goal %s: %s (%s)" (text_of (member "goal" worktree |> member "id")) (text_of (member "goal" worktree |> member "text")) (match text_of (member "goal" worktree |> member "ended") with "" -> "running" | ended -> ended)
      | "agent" -> Printf.sprintf "agent %s: %s (%s)" (text_of (member "agent" worktree |> member "id")) (text_of (member "agent" worktree |> member "task")) (text_of (member "agent" worktree |> member "state"))
      | kind -> kind
    in
    [ Printf.sprintf "    %-28s %-22s %s, %d changes" (match text_of (member "relative" worktree) with "" -> "." | relative -> relative) (text_of (member "branch" worktree)) label changes ]
  in
  let sent told =
    match (member "followed" told, member "changed" told, member "asked" told) with
    | (`Assoc _ as followed), _, _ -> [ Printf.sprintf "%s goes on: turn %s" (text_of (member "goal" followed)) (text_of (member "turn" followed)) ]
    | _, (`Assoc _ as changed), _ -> [ Printf.sprintf "%s now runs with %s" (text_of (member "goal" changed)) (Yojson.Safe.to_string (member "setting" changed)) ]
    | _, _, (`Assoc _ as asked) -> [ Printf.sprintf "%s waits for your yes (%s); teaide send %s Allow" (text_of (member "goal" asked)) (text_of (member "decision" asked)) (text_of (member "decision" asked)) ]
    | _ -> [ Yojson.Safe.to_string told ]
  in
  let project_line project =
    Printf.sprintf "%-4s %-9s %s  %s" (text_of (member "id" project)) (text_of (member "state" project)) (text_of (member "path" project)) (text_of (member "url" project))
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
      match answered with Ok json -> shown Text json (fun _ -> [ "the daemon stops" ]) | Error failure -> fail Text failure)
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
          | Ok json -> shown output json (fun json -> [ text_of (member "project" json |> member "url") ])
          | Error failure -> fail output failure)
  | Close { project; host } -> (
      let project = match (numbered 'p' project, host) with Some id, _ -> id | None, Some _ -> project | None, None -> absolute project in
      let* closed = ask ?host (Close { project }) in
      match closed with Ok json -> shown Text json (fun json -> [ text_of (member "project" json) ^ " " ^ text_of (member "was" json) ]) | Error failure -> fail Text failure)
  | Ls { scope; output } ->
      started output (fun () ->
          let worktrees project =
            Lwt.map
              (function Ok json -> member "worktrees" json | Error failure -> `Assoc [ ("error", failure) ])
              (ask ?host:scope.host (Call { project; integration = "node"; tool = "worktrees"; arguments = `Assoc [] }))
          in
          match scope.project with
          | Some _ -> project_of output scope (fun project -> Lwt.bind (worktrees project) (fun listed -> shown output (`Assoc [ ("project", `String project); ("worktrees", listed) ]) (fun _ -> List.concat_map worktree_lines (items listed))))
          | None -> (
              let* listed = ask ?host:scope.host Projects in
              match listed with
              | Error failure -> fail output failure
              | Ok json ->
                  let* projects =
                    Lwt_list.map_p
                      (fun project ->
                        match member "state" project with
                        | `String "running" -> Lwt.map (fun listed -> `Assoc (to_assoc project @ [ ("worktrees", listed) ])) (worktrees (text_of (member "id" project)))
                        | _ -> Lwt.return project)
                      (items (member "projects" json))
                  in
                  shown output (`Assoc [ ("projects", `List projects) ]) (fun _ ->
                      match projects with
                      | [] -> [ "no projects are open; teaide open FOLDER opens one" ]
                      | _ -> List.concat_map (fun project -> project_line project :: List.concat_map worktree_lines (items (member "worktrees" project))) projects)))
  | Run { goal; scope; timeout; person; output = _ } ->
      started Json (fun () ->
          call Json scope "agents" "start_goal" [ ("text", `String goal) ] (fun project begun ->
              let id = text_of (member "goal" begun) in
              let deadline = Option.map (fun seconds -> Unix.gettimeofday () +. float_of_int seconds) timeout in
              let late () = Option.fold ~none:`On_time ~some:(fun deadline -> if Unix.gettimeofday () > deadline then `Late else `On_time) deadline in
              let rec watch () =
                let seconds = Option.fold ~none:60 ~some:(fun deadline -> max 1 (min 60 (int_of_float (deadline -. Unix.gettimeofday ())))) deadline in
                let* waited = ask ?host:scope.host (Call { project; integration = "agents"; tool = "wait"; arguments = `Assoc [ ("goal", `String id); ("seconds", `Int seconds) ] }) in
                match waited with
                | Error failure -> Lwt.return_error failure
                | Ok json -> (
                    match (text_of (member "outcome" json), person, late ()) with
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
                  let* told = ask ?host:scope.host (Call { project; integration = "agents"; tool = "timeline"; arguments = `Assoc [ ("id", `String id) ] }) in
                  let ended = text_of (member "goal" waited |> member "ended") in
                  print
                    (`Assoc
                      [
                        ("project", `String project);
                        ("goal", `String id);
                        ("outcome", `String (match how with `Ended -> "ended" | `Needs_person -> "needs_person" | `Late -> "timed_out"));
                        ("ended", `String ended);
                        ("waiting", member "waiting" waited);
                        ("timeline", match told with Ok json -> member "events" json | Error failure -> `Assoc [ ("error", failure) ]);
                      ]);
                  Lwt.return (match (how, ended) with `Ended, "done" -> Done | `Ended, _ -> Goal_failed | `Needs_person, _ -> Needs_person | `Late, _ -> Timed_out)))
  | Logs { item; scope; output } ->
      started output (fun () ->
          let id = match item with Goal id | Agent id -> id in
          call output scope "agents" "timeline" [ ("id", `String id) ] (fun _ told -> shown output told (fun told -> List.map event_line (items (member "events" told)))))
  | Attach { item; scope; output } ->
      started output (fun () ->
          project_of output scope (fun project ->
              let tool name arguments = ask ?host:scope.host (Call { project; integration = "agents"; tool = name; arguments = `Assoc arguments }) in
              let id = match item with Goal id | Agent id -> id in
              let rec follow last =
                let* told = tool "timeline" [ ("id", `String id) ] in
                match told with
                | Error failure -> fail output failure
                | Ok json -> (
                    let fresh = List.filter (fun event -> to_int (member "seq" event) > last) (items (member "events" json)) in
                    List.iter (fun event -> match output with Json -> print_endline (Yojson.Safe.to_string event) | Text -> print_endline (event_line event)) fresh;
                    let last = List.fold_left (fun last event -> max last (to_int (member "seq" event))) last fresh in
                    let* finished =
                      match item with
                      | Goal goal ->
                          Lwt.map
                            (function Ok json -> List.find_map (fun row -> if member "id" row = `String goal && text_of (member "ended" row) <> "" then Some () else None) (items (member "goals" json)) | Error _ -> None)
                            (tool "goals" [])
                      | Agent agent ->
                          Lwt.map
                            (function
                              | Ok json ->
                                  List.find_map
                                    (fun row -> match (member "id" row, text_of (member "state" row)) with `String found, ("done" | "failed" | "stopped") when found = agent -> Some () | _ -> None)
                                    (items (member "agents" json))
                              | Error _ -> None)
                            (tool "agents" [])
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
                      (Command { project; command = `Assoc [ ("kind", `String "decision.answer"); ("payload", `Assoc [ ("decision", `String question); ("choice", `String text) ]) ] })
                  in
                  match sent with Ok _ -> shown Text `Null (fun _ -> [ "answered " ^ question ]) | Error failure -> fail Text failure)
          | To_agent agent -> call Text scope "agents" "send" [ ("agent", `String agent); ("text", `String text); ("keep", `String "here") ] (fun _ told -> shown Text told sent)
          | To_goal goal -> call Text scope "agents" "send" [ ("goal", `String goal); ("text", `String text); ("keep", `String "here") ] (fun _ told -> shown Text told sent))
  | Sessions { query; scope; output } ->
      started output (fun () ->
          call output scope "agents" "sessions" (Option.fold ~none:[] ~some:(fun query -> [ ("query", `String query) ]) query) (fun _ listed ->
              shown output listed (fun listed ->
                  match items (member "sessions" listed) with
                  | [] -> [ "no sessions yet; teaide run GOAL starts one" ]
                  | rows ->
                      List.map
                        (fun row ->
                          Printf.sprintf "%s %-26s %-9s %-10s %s"
                            (match member "pinned" row with `Bool true -> "*" | _ -> " ")
                            (text_of (member "id" row)) (text_of (member "kind" row)) (text_of (member "standing" row)) (text_of (member "title" row)))
                        rows)))
  | Rewind { goal; scope } ->
      started Text (fun () ->
          call Text scope "agents" "rewind" [ ("goal", `String goal) ] (fun _ rewound ->
              shown Text rewound (fun rewound -> [ Printf.sprintf "rewound %s: turn %s is taken back" goal (text_of (member "turn" rewound)) ])))
  | Wait { goal; scope; timeout; output } ->
      started output (fun () ->
          project_of output scope (fun project ->
              let deadline = Unix.gettimeofday () +. float_of_int (Option.value ~default:3600 timeout) in
              let rec watch () =
                let seconds = max 1 (min 60 (int_of_float (deadline -. Unix.gettimeofday ()))) in
                let* waited = ask ?host:scope.host (Call { project; integration = "agents"; tool = "wait"; arguments = `Assoc [ ("goal", `String goal); ("seconds", `Int seconds) ] }) in
                match waited with
                | Error failure -> fail output failure
                | Ok json -> (
                    let line = [ goal ^ " " ^ text_of (member "outcome" json) ] in
                    match text_of (member "outcome" json) with
                    | "ended" -> Lwt.map (fun _ -> match text_of (member "goal" json |> member "ended") with "done" -> Done | _ -> Goal_failed) (shown output json (fun _ -> line))
                    | "needs_you" -> Lwt.map (fun _ -> Needs_person) (shown output json (fun _ -> line))
                    | _ when Unix.gettimeofday () >= deadline -> Lwt.map (fun _ -> Timed_out) (shown output json (fun _ -> line))
                    | _ -> watch ())
              in
              watch ()))
  | Stop { item; scope } ->
      started Text (fun () ->
          let tool, key, id = match item with Goal id -> ("stop_goal", "goal", id) | Agent id -> ("stop_agent", "agent", id) in
          call Text scope "agents" tool [ (key, `String id) ] (fun _ stopped -> shown Text stopped (fun _ -> [ "stopped " ^ id ])))
  | Permit { consent; grant; scope } ->
      started Text (fun () ->
          project_of Text scope (fun project ->
              let given, command =
                match grant with
                | Once -> ("once", "consent.answer")
                | Always -> ("always", "consent.answer")
                | Deny -> ("deny", "consent.answer")
                | Grant_revoked -> ("revoke", "consent.revoke")
              in
              let payload = ("consent", `String consent) :: (match grant with Grant_revoked -> [] | Once | Always | Deny -> [ ("grant", `String given) ]) in
              let* sent = ask ?host:scope.host (Command { project; command = `Assoc [ ("kind", `String command); ("payload", `Assoc payload) ] }) in
              match sent with Ok _ -> shown Text `Null (fun _ -> [ consent ^ " " ^ given ]) | Error failure -> fail Text failure))
  | Threads { worktree; branch; scope; output } ->
      started output (fun () ->
          call output scope "agents" "threads"
            (Option.fold ~none:[] ~some:(fun worktree -> [ ("worktree", `String worktree) ]) worktree @ Option.fold ~none:[] ~some:(fun branch -> [ ("branch", `String branch) ]) branch)
            (fun _ threads ->
              shown output threads (fun threads ->
                  match items (member "threads" threads) with
                  | [] -> [ "no threads here" ]
                  | rows ->
                      List.map
                        (fun row ->
                          Printf.sprintf "%s  %-40s %s turns  started on %s" (text_of (member "id" row)) (text_of (member "title" row)) (text_of (member "turns" row))
                            (text_of (member "origin" row |> member "worktree")))
                        rows)))
  | Thread { thread; scope; output } ->
      started output (fun () -> call output scope "agents" "thread" [ ("thread", `String thread) ] (fun _ found -> shown output found (fun found -> [ Yojson.Safe.pretty_to_string found ])))
  | Usage { scope; output } ->
      started output (fun () ->
          call output scope "agents" "usage" [] (fun _ spent ->
              shown output spent (fun spent ->
                  Printf.sprintf "%s tokens" (text_of (member "tokens" spent))
                  :: List.map (fun goal -> Printf.sprintf "  %-5s %8s / %-8s %s" (text_of (member "id" goal)) (text_of (member "tokens" goal)) (text_of (member "budget" goal)) (text_of (member "text" goal))) (items (member "goals" spent)))))
  | Remote { remote; output } ->
      started output (fun () ->
          let* connected = ask (Connect remote) in
          match (connected, remote.target.path) with
          | Error failure, _ -> fail output failure
          | Ok json, None -> shown output json (fun json -> [ "connected to " ^ text_of (member "host" json |> member "id") ])
          | Ok json, Some folder -> (
              let host = Node.Target.key remote.target in
              let* opened = ask ~host (Open { folder }) in
              match opened with
              | Ok project ->
                  shown output (`Assoc [ ("host", member "host" json); ("project", member "project" project) ]) (fun _ ->
                      [ "connected to " ^ host; text_of (member "project" project |> member "url") ])
              | Error failure -> fail output failure))
  | Hosts output ->
      started output (fun () ->
          let* listed = ask Hosts in
          match listed with
          | Ok json ->
              shown output json (fun json ->
                  match items (member "hosts" json) with
                  | [] -> [ "no hosts; teaide remote user@host connects one" ]
                  | hosts -> List.map (fun host -> Printf.sprintf "%-32s %s" (text_of (member "id" host)) (text_of (member "state" host))) hosts)
          | Error failure -> fail output failure)
  | Disconnect { host } -> (
      let* dropped = ask (Disconnect { host }) in
      match dropped with Ok json -> shown Text json (fun _ -> [ "disconnected " ^ host ]) | Error failure -> fail Text failure)
  | Version output -> (
      match Node.Bundle.local ~executable with
      | Ok bundle ->
          shown output
            (`Assoc
              [
                ("version", `String Node.Release.version);
                ("protocol", `Int Node.Control.version);
                ("build", `String bundle.build);
                ("platform", `String (Node.Bundle.Platform.to_string (Node.Bundle.Platform.local ())));
              ])
            (fun json -> [ Printf.sprintf "teaide %s, build %s, protocol %d, %s" Node.Release.version (String.sub bundle.build 0 12) Node.Control.version (text_of (member "platform" json)) ])
      | Error (`Bundle error) -> fail output (Node.Bundle.json_of_error error))
  | Bundle { out } -> (
      match Node.Bundle.local ~executable with
      | Error (`Bundle error) -> fail Text (Node.Bundle.json_of_error error)
      | Ok bundle -> (
          let stage = Node.Bundle.stage bundle in
          let status = Sys.command (Printf.sprintf "COPYFILE_DISABLE=1 tar -c -h -f %s -C %s ." (Filename.quote (absolute out)) (Filename.quote stage)) in
          ignore (Sys.command ("rm -rf " ^ Filename.quote stage));
          match status with
          | 0 -> shown Text `Null (fun _ -> [ Printf.sprintf "%s: build %s for %s" out bundle.build (Node.Bundle.Platform.to_string (Node.Bundle.Platform.local ())) ])
          | _ -> fail Text (Node.Fault.json { (Node.Fault.coded "bundle_failed") with file = Some out })))
