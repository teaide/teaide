open Lwt.Syntax

(** What one worktree is for, as its branch tells: the person's checkout, a goal's, an agent's of a goal, or another. *)
type role = Main | Of_goal of string | Of_agent of { goal : string; agent : string } | Other

let host hub ~project =
  let socket = Option.bind (Sys.getenv_opt "TEAIDE_DAEMON_SOCKET") (function "" -> None | path -> Some path) in
  let id = Sys.getenv_opt "TEAIDE_PROJECT_ID" in
  let root = try Unix.realpath project with Unix.Unix_error _ -> project in
  let text key arguments = match Yojson.Safe.Util.member key arguments with `String "" -> None | `String value -> Some value | _ -> None in
  let daemon ?host request =
    Option.fold
      ~none:(Lwt.return_error (Control.failure "no_daemon" [ ("fix", `String "start this project with teaide open, so the daemon runs it") ]))
      ~some:(fun socket -> Client.request ~socket ?host request)
      socket
  in
  let git cwd arguments = Lwt.catch (fun () -> Lwt_process.pread ~cwd ~stderr:`Dev_null ("git", Array.of_list ("git" :: arguments))) (fun _ -> Lwt.return "") in
  let lines text = List.filter (fun line -> line <> "") (String.split_on_char '\n' text) in
  let numbered prefix text =
    String.length text > 1 && text.[0] = prefix && String.for_all (function '0' .. '9' -> true | _ -> false) (String.sub text 1 (String.length text - 1))
  in
  let role path branch =
    if path = root then Main
    else
      match Option.map (String.split_on_char '-') (Option.bind branch (fun branch -> if String.starts_with ~prefix:"teaide/" branch then Some (String.sub branch 7 (String.length branch - 7)) else None)) with
      | Some [ goal ] when numbered 'g' goal -> Of_goal goal
      | Some [ goal; agent ] when numbered 'g' goal && numbered 'a' agent -> Of_agent { goal; agent }
      | Some _ | None -> Other
  in
  let rows tool key =
    Lwt.map
      (function Ok json -> (match Yojson.Safe.Util.member key json with `List rows -> rows | _ -> []) | Error _ -> [])
      (Integration.Hub.call hub ~integration:"agents" ~tool (`Assoc []))
  in
  let found key value rows = List.find_opt (fun row -> Yojson.Safe.Util.member key row = `String value) rows in
  let worktrees () =
    let* listed = git root [ "worktree"; "list"; "--porcelain" ] in
    let blocks =
      List.fold_left
        (fun blocks line ->
          match (String.index_opt line ' ', blocks) with
          | Some at, current :: rest when String.sub line 0 at <> "worktree" -> ((String.sub line 0 at, String.sub line (at + 1) (String.length line - at - 1)) :: current) :: rest
          | Some at, _ when String.sub line 0 at = "worktree" -> [ ("worktree", String.sub line (at + 1) (String.length line - at - 1)) ] :: blocks
          | _, current :: rest -> ((line, "") :: current) :: rest
          | _, [] -> blocks)
        [] (lines listed)
      |> List.rev
    in
    let* goals = rows "goals" "goals" and* agents = rows "agents" "agents" in
    let* main_head = Lwt.map String.trim (git root [ "rev-parse"; "HEAD" ]) in
    let threads = Integration.Hub.tool hub ~integration:"agents" ~tool:"threads" in
    let* entries =
      Lwt_list.map_p
        (fun block ->
          let path = Option.value ~default:"" (List.assoc_opt "worktree" block) in
          let path = try Unix.realpath path with Unix.Unix_error _ -> path in
          let branch = Option.map (fun ref -> if String.starts_with ~prefix:"refs/heads/" ref then String.sub ref 11 (String.length ref - 11) else ref) (List.assoc_opt "branch" block) in
          let role = role path branch in
          let* base = match role with Main -> Lwt.return "HEAD" | Of_goal _ | Of_agent _ | Other -> Lwt.map String.trim (git path [ "merge-base"; "HEAD"; main_head ]) in
          let* diff = git path [ "diff"; "--name-status"; (match base with "" -> "HEAD" | base -> base) ] in
          let* status = git path [ "status"; "--porcelain" ] in
          let changes =
            List.filter_map
              (fun line -> match String.split_on_char '\t' line with [ state; file ] -> Some (`Assoc [ ("status", `String state); ("path", `String file) ]) | _ -> None)
              (lines diff)
            @ List.filter_map
                (fun line -> if String.starts_with ~prefix:"?? " line then Some (`Assoc [ ("status", `String "?"); ("path", `String (String.sub line 3 (String.length line - 3))) ]) else None)
                (lines status)
          in
          let relative =
            if path = root then "" else if String.starts_with ~prefix:(root ^ "/") path then String.sub path (String.length root + 1) (String.length path - String.length root - 1) else path
          in
          let* thread_list =
            match threads with
            | Ok _ ->
                Lwt.map
                  (function Ok json -> Yojson.Safe.Util.member "threads" json | Error _ -> `Null)
                  (Integration.Hub.call hub ~integration:"agents" ~tool:"threads" (`Assoc [ ("worktree", `String (match relative with "" -> "." | relative -> relative)); ("state", `String "all") ]))
            | Error _ -> Lwt.return `Null
          in
          let optional = Option.fold ~none:`Null ~some:(fun row -> row) in
          Lwt.return
            (`Assoc
              ([
                 ("path", `String path);
                 ("relative", `String relative);
                 ("branch", Option.fold ~none:`Null ~some:(fun branch -> `String branch) branch);
                 ("head", `String (Option.value ~default:"" (List.assoc_opt "HEAD" block)));
                 ("changes", `List (List.filteri (fun at _ -> at < 300) changes));
                 ("threads", thread_list);
               ]
              @
              match role with
              | Main -> [ ("kind", `String "main") ]
              | Other -> [ ("kind", `String "other") ]
              | Of_goal goal ->
                  [
                    ("kind", `String "goal");
                    ("goal", optional (found "id" goal goals));
                    ("agents", `List (List.filter (fun agent -> Yojson.Safe.Util.member "goal" agent = `String goal) agents));
                  ]
              | Of_agent { goal; agent } -> [ ("kind", `String "agent"); ("goal", optional (found "id" goal goals)); ("agent", optional (found "id" agent agents)) ])))
        blocks
    in
    Lwt.return_ok
      (`Assoc
        [
          ("project", `Assoc [ ("id", Option.fold ~none:`Null ~some:(fun id -> `String id) id); ("path", `String root) ]);
          ("threads", `String (match threads with Ok _ -> "supported" | Error _ -> "unsupported"));
          ("worktrees", `List entries);
        ])
  in
  let schema properties required =
    `Assoc
      [
        ("type", `String "object");
        ("properties", `Assoc (List.map (fun (key, about) -> (key, `Assoc [ ("type", `String "string"); ("description", `String about) ])) properties));
        ("required", `List (List.map (fun key -> `String key) required));
      ]
  in
  let tool name about access properties required serve : Integration.Hub.served = { tool = { name; about; access; schema = schema properties required }; serve } in
  let host_argument = ("host", "A connected host's id or name; this machine when left out.") in
  let needed key arguments found = Option.fold ~none:(Lwt.return_error (Control.failure "missing_argument" [ ("argument", `String key) ])) ~some:found (text key arguments) in
  Integration.Hub.host hub ~name:"node" ~title:"Projects and hosts" ~category:"TeaIDE" ~changed:(fun () -> Lwt_unix.sleep 5.)
    [
      tool "here" "This project: its id on this machine's daemon, its folder, and whether a daemon runs it." Reads [] [] (fun _ ->
          Lwt.return_ok
            (`Assoc
              [
                ("project", Option.fold ~none:`Null ~some:(fun id -> `String id) id);
                ("path", `String root);
                ("machine", `String (Unix.gethostname ()));
                ("daemon", `Bool (Option.is_some socket));
              ]));
      tool "hosts" "This machine and every remote host it connects to over ssh, with each one's connection state." Reads [] [] (fun _ ->
          let* answered = daemon Hosts in
          let remote = match answered with Ok json -> (match Yojson.Safe.Util.member "hosts" json with `List hosts -> hosts | _ -> []) | Error _ -> [] in
          Lwt.return_ok
            (`Assoc
              [
                ( "hosts",
                  `List
                    (`Assoc [ ("id", `String "local"); ("name", `String (Unix.gethostname ())); ("state", `String (match answered with Ok _ -> "connected" | Error _ -> "no_daemon")) ]
                    :: remote) );
              ]));
      tool "projects" "The projects open on a machine: folder, state and address." Reads [ host_argument ] [] (fun arguments -> daemon ?host:(text "host" arguments) Projects);
      tool "worktrees" "A project's worktrees: the main checkout and each goal's and agent's, with branch, changes, goal, agents and threads."
        Reads
        [ ("project", "A project id or folder; this project when left out."); host_argument ]
        [] (fun arguments ->
          match (text "project" arguments, text "host" arguments) with
          | None, None -> worktrees ()
          | Some project, None when Some project = id || project = root -> worktrees ()
          | project, host ->
              Option.fold
                ~none:(Lwt.return_error (Control.failure "missing_argument" [ ("argument", `String "project") ]))
                ~some:(fun project -> daemon ?host (Call { project; integration = "node"; tool = "worktrees"; arguments = `Assoc [] }))
                project);
      tool "thread" "One Ask thread with every turn, from this project or, through the daemon, from another project or host."
        Reads
        [ ("thread", "The thread's id."); ("project", "A project id or folder; this project when left out."); host_argument ]
        [ "thread" ]
        (fun arguments ->
          needed "thread" arguments (fun thread ->
              let asked = `Assoc [ ("thread", `String thread) ] in
              match (text "project" arguments, text "host" arguments) with
              | None, None ->
                  Lwt.map (Result.map_error (fun error -> Integration.Hub.json_of_error error)) (Integration.Hub.call hub ~integration:"agents" ~tool:"thread" asked)
              | Some project, None when Some project = id || project = root ->
                  Lwt.map (Result.map_error (fun error -> Integration.Hub.json_of_error error)) (Integration.Hub.call hub ~integration:"agents" ~tool:"thread" asked)
              | project, host ->
                  Option.fold
                    ~none:(Lwt.return_error (Control.failure "missing_argument" [ ("argument", `String "project") ]))
                    ~some:(fun project -> daemon ?host (Call { project; integration = "agents"; tool = "thread"; arguments = asked }))
                    project));
      tool "open" "Opens a folder as a project on a machine and answers its address; on a remote host, through a local port that ssh carries."
        Changes
        [ ("folder", "The project's folder on that machine."); host_argument ]
        [ "folder" ]
        (fun arguments -> needed "folder" arguments (fun folder -> daemon ?host:(text "host" arguments) (Open { folder })));
      tool "close" "Closes a project: its core stops; its log, worktrees and files stay." Changes [ ("project", "A project id or folder."); host_argument ] [ "project" ]
        (fun arguments -> needed "project" arguments (fun project -> daemon ?host:(text "host" arguments) (Close { project })));
      tool "connect" "Connects to a host over the person's own ssh, installs or updates TeaIDE there, and starts or reuses its daemon."
        Changes
        [
          ("target", "user@host, user@host:port, or an alias from the ssh config.");
          ("accept_new", "yes to trust a host key never seen before (ssh's accept-new).");
          ("remote_home", "Where TeaIDE lives on the host, relative to its home folder; .teaide by default.");
        ]
        [ "target" ]
        (fun arguments ->
          needed "target" arguments (fun given ->
              match Target.parse given with
              | Error (`Target error) -> Lwt.return_error (Target.json_of_error error)
              | Ok target ->
                  daemon
                    (Connect
                       {
                         target;
                         config = None;
                         home = text "remote_home" arguments;
                         trust = (match text "accept_new" arguments with Some ("yes" | "true") -> Accept_new | Some _ | None -> Known_hosts);
                         jump = [];
                         env = [];
                       })));
      tool "disconnect" "Drops the ssh connection to a host; its daemon and agents keep running there." Changes [ ("host", "The host's id or name.") ] [ "host" ]
        (fun arguments -> needed "host" arguments (fun host -> daemon (Disconnect { host })));
    ]
