open Lwt.Syntax

(** What one worktree is for, as its branch tells: the person's checkout, a goal's, an agent's of a goal, or another. *)
type role = Main | Of_goal of string | Of_agent of { goal : string; agent : string } | Other

type room = Launcher of { started_in : string } | Project

let host hub ~project ~room =
  let socket =
    match room with
    | Project -> Option.bind (Sys.getenv_opt "TEAIDE_DAEMON_SOCKET") (function "" -> None | path -> Some path)
    | Launcher _ -> Some (Home.socket (Home.resolve ()))
  in
  let id = Sys.getenv_opt "TEAIDE_PROJECT_ID" in
  let root = try Unix.realpath project with Unix.Unix_error _ -> project in
  let text key arguments = match Yojson.Safe.Util.member key arguments with `String "" -> None | `String value -> Some value | _ -> None in
  let registry () =
    match Yojson.Safe.from_file (Home.registry (Home.resolve ())) with
    | exception (Sys_error _ | Yojson.Json_error _) -> []
    | json -> Result.fold ~ok:Registry.entries ~error:(fun _ -> []) (Registry.of_json json)
  in
  let daemon ?host request =
    Option.fold
      ~none:(Lwt.return_error (Control.failure "no_daemon" [ ("fix", `String "start this project with teaide open, so the daemon runs it") ]))
      ~some:(fun socket ->
        let* answered = Client.request ~socket ?host request in
        match (answered, room) with
        | Error failure, Launcher _ when Control.code failure = "daemon_unreachable" ->
            let* started = Daemon.start (Home.resolve ()) ~executable:Sys.executable_name in
            Result.fold ~ok:(fun _ -> Client.request ~socket ?host request) ~error:Lwt.return_error started
        | answered, (Launcher _ | Project) -> Lwt.return answered)
      socket
  in
  let open_folder ?host folder =
    match (socket, host) with
    | None, (None | Some "local") ->
        let home = Home.resolve () in
        let request () = Client.request ~socket:(Home.socket home) (Open { folder }) in
        let* answered = request () in
        (match answered with
        | Error failure when Control.code failure = "daemon_unreachable" ->
            let* started = Daemon.start home ~executable:Sys.executable_name in
            Result.fold ~ok:(fun _ -> request ()) ~error:Lwt.return_error started
        | _ -> Lwt.return answered)
    | _ -> daemon ?host (Open { folder })
  in
  let git cwd arguments = Lwt.catch (fun () -> Lwt_process.pread ~cwd ~stderr:`Dev_null ("git", Array.of_list ("git" :: arguments))) (fun _ -> Lwt.return "") in
  let run_git cwd arguments =
    Lwt.catch
      (fun () ->
        let command = ("git", Array.of_list ("git" :: arguments)) in
        let env = Array.append [| "GIT_TERMINAL_PROMPT=0" |] (Unix.environment ()) in
        Lwt_process.with_process_full ~cwd ~env command (fun process ->
            let* report = Lwt_io.read process#stderr and* _ = Lwt_io.read process#stdout in
            let* status = process#status in
            Lwt.return (match status with Unix.WEXITED 0 -> Ok () | Unix.WEXITED _ | Unix.WSIGNALED _ | Unix.WSTOPPED _ -> Error (String.trim report))))
      (fun failure -> Lwt.return_error (Printexc.to_string failure))
  in
  let expand path =
    let home = Option.value ~default:"/" (Sys.getenv_opt "HOME") in
    if path = "~" then home else if String.starts_with ~prefix:"~/" path then Filename.concat home (String.sub path 2 (String.length path - 2)) else path
  in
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
  let tool name about access properties required serve : Integration.Hub.served = { tool = { name; about; access; schema = schema properties required; answer = None }; serve } in
  let host_argument = ("host", "A connected host's id or name; this machine when left out.") in
  let needed key arguments found = Option.fold ~none:(Lwt.return_error (Control.failure "missing_argument" [ ("argument", `String key) ])) ~some:found (text key arguments) in
  let cloned url wanted =
    let taken path = Sys.file_exists path && ((not (Sys.is_directory path)) || Sys.readdir path <> [||]) in
    match List.find_opt (fun path -> not (taken path)) (wanted :: List.init 98 (fun at -> Printf.sprintf "%s-%d" wanted (at + 2))) with
    | None -> Lwt.return_error (Control.failure "folder_not_empty" [ ("path", `String wanted) ])
    | Some folder ->
        let* () = Lwt.catch (fun () -> Lwt_unix.mkdir (Filename.dirname folder) 0o755) (fun _ -> Lwt.return_unit) in
        let* cloned = run_git (Filename.dirname folder) [ "clone"; "--"; url; folder ] in
        Result.fold
          ~error:(fun report -> Lwt.return_error (Control.failure "clone_failed" [ ("url", `String url); ("report", `String report) ]))
          ~ok:(fun () -> daemon (Open { folder }))
          cloned
  in
  let looked tool arguments =
    let scope = Projects.Scope.of_environment () in
    let refused code path = Lwt.return_error (Control.failure code [ ("path", `String path) ]) in
    match Projects.Lookup.read scope ~projects:(Projects.Lookup.projects ()) ~tool arguments with
    | Error (Missing key) -> Lwt.return_error (Control.failure "missing_argument" [ ("argument", `String key) ])
    | Error (Outside path) -> refused "outside_search_roots" path
    | Error (Not_a_folder path) -> refused "not_a_folder" path
    | Error (Not_a_name name) -> Lwt.return_error (Control.failure "not_a_name" [ ("name", `String name) ])
    | Error (Not_a_lookup tool) -> Lwt.return_error (Control.failure "unknown_tool" [ ("tool", `String tool) ])
    | Error (Not_a_work work) -> Lwt.return_error (Control.failure "not_a_work" [ ("work", `String work); ("fix", `String "new or same") ])
    | Error (Not_a_branch name) -> Lwt.return_error (Control.failure "not_a_branch" [ ("name", `String name) ])
    | Ok (Find { name; under }) ->
        let current = match room with Project -> [ root ] | Launcher _ -> [] in
        let reached paths = List.filter_map (fun path -> Option.map Projects.Scope.path (Projects.Scope.place scope path)) paths in
        let known = reached (current @ List.map (fun (entry : Registry.entry) -> entry.folder.real) (registry ())) in
        let matched = Discovery.named ~roots:(List.map (fun path -> (path, 0)) known) name in
        let searched = match under with Some place -> [ place ] | None -> Projects.Scope.starts scope in
        let+ paths, within =
          match (matched, under) with
          | _ :: _, None -> Lwt.return (matched, [])
          | [], _ | _ :: _, Some _ ->
              Lwt.map
                (fun found -> (reached found, List.map Projects.Scope.path searched))
                (Lwt_preemptive.detach (Discovery.named ~roots:(List.map (fun place -> (Projects.Scope.path place, 4)) searched)) name)
        in
        Ok
          (`Assoc
            [
              ("searched", `List (List.map (fun path -> `String path) within));
              ( "projects",
                `List
                  (List.map
                     (fun path ->
                       `Assoc
                         [
                           ("path", `String path);
                           ("name", `String (Filename.basename path));
                           ("branch", Recent.branch_to_json (Recent.read path).branch);
                           ("remote", Option.fold ~none:`Null ~some:(fun url -> `String url) (Discovery.remote path));
                         ])
                     paths) );
            ])
    | Ok (Listing place) -> (
        let path = Projects.Scope.path place in
        match Sys.readdir path with
        | exception Sys_error _ -> Lwt.return_error (Registry.Folder.json_of_error (Registry.Folder.Missing path))
        | names ->
            Lwt.return_ok
              (`Assoc
                [
                  ("path", `String path);
                  ( "folders",
                    `List
                      (List.filteri
                         (fun at _ -> at < 500)
                         (List.filter_map
                            (fun name ->
                              let full = Filename.concat path name in
                              if String.starts_with ~prefix:"." name || not (try Sys.is_directory full with Sys_error _ -> false) then None
                              else
                                Some
                                  (`Assoc
                                    [
                                      ("name", `String name);
                                      ("path", `String full);
                                      ( "kind",
                                        `String
                                          (if Sys.file_exists (Filename.concat full ".teaide") then "project"
                                           else if Sys.file_exists (Filename.concat full ".git") then "repository"
                                           else "folder") );
                                    ]))
                            (List.sort (fun left right -> compare (String.lowercase_ascii left) (String.lowercase_ascii right)) (Array.to_list names)))) );
                ]))
    | Ok (Run line) -> (
        let answered code output = Ok (`Assoc [ ("line", `String line); ("code", `Int code); ("output", `String output) ]) in
        match scope with
        | Scratch _ -> (
            let stub = Option.value ~default:"" (Sys.getenv_opt "TEAIDE_COMMAND_STUB") in
            let file = match String.starts_with ~prefix:"file://" stub with true -> String.sub stub 7 (String.length stub - 7) | false -> stub in
            let recorded =
              match Yojson.Safe.from_file file with
              | exception (Sys_error _ | Yojson.Json_error _) -> []
              | json -> (match Yojson.Safe.Util.member "commands" json with `List rows -> rows | _ -> [])
            in
            match List.find_opt (fun row -> Yojson.Safe.Util.member "line" row = `String line) recorded with
            | Some row ->
                Lwt.return
                  (answered
                     (match Yojson.Safe.Util.member "code" row with `Int code -> code | _ -> 0)
                     (match Yojson.Safe.Util.member "output" row with `String output -> output | _ -> ""))
            | None -> Lwt.return_error (Control.failure "scratch_command" [ ("line", `String line); ("fix", `String "a scratch run answers only the commands its TEAIDE_COMMAND_STUB file names") ]))
        | Person { home } ->
            Lwt.catch
              (fun () ->
                Lwt_process.with_process_full ~timeout:20. ~cwd:home ("/bin/sh", [| "/bin/sh"; "-c"; line |]) (fun process ->
                    let* () = Lwt_io.close process#stdin in
                    let* out = Lwt_io.read process#stdout and* err = Lwt_io.read process#stderr in
                    let+ status = process#status in
                    let output = out ^ err in
                    let output = match String.length output > 65_536 with true -> String.sub output 0 65_536 | false -> output in
                    answered (match status with Unix.WEXITED code -> code | Unix.WSIGNALED _ | Unix.WSTOPPED _ -> 124) output))
              (fun failure -> Lwt.return_error (Control.failure "command_failed" [ ("line", `String line); ("report", `String (Printexc.to_string failure)) ])))
    | Ok (Open place) -> open_folder (Projects.Scope.path place)
    | Ok (Clone { url; into }) -> cloned url (Projects.Scope.path into)
    | Ok (Ask _) -> Lwt.return_error (Control.failure "only_agents_ask" [ ("fix", `String "an agent's call asks the person in its chat") ])
    | Ok (Move _) -> Lwt.return_error (Control.failure "only_agents_move" [ ("fix", `String "an agent's call moves the chat it works for") ])
    | Ok (Work _) -> Lwt.return_error (Control.failure "only_agents_work" [ ("fix", `String "a chat's turn starts work on its request") ])
    | Ok (Worktree _) -> Lwt.return_error (Control.failure "only_agents_branch" [ ("fix", `String "an agent's call moves the chat it works for into a new worktree") ])
    | Ok (Unworktree _) -> Lwt.return_error (Control.failure "only_agents_unbranch" [ ("fix", `String "an agent's call removes a worktree of the project its chat is in") ])
  in
  Integration.Hub.host hub ~name:"node" ~title:"Projects and hosts" ~category:"TeaIDE" ~changed:(fun () -> Lwt_unix.sleep 5.)
    [
      tool "here"
        "Where this core runs: the launcher, with no project open, or a project with its id on this machine's daemon, its folder, \
         whether a daemon runs it, what its checkout is on, the model its agents use, TeaIDE's version and the tools this machine lacks."
        Reads [] [] (fun _ ->
          let checkout = Recent.read root in
          Lwt.return_ok
            (`Assoc
              [
                ("kind", `String (match room with Launcher _ -> "launcher" | Project -> "project"));
                ( "started_in",
                  match room with
                  | Launcher { started_in }
                    when started_in <> Option.value ~default:"" (Sys.getenv_opt "HOME") && (Recent.read started_in).branch <> Recent.No_repository ->
                      `String started_in
                  | Launcher _ | Project -> `Null );
                ("project", Option.fold ~none:`Null ~some:(fun id -> `String id) id);
                ("path", `String root);
                ("name", `String checkout.name);
                ("machine", `String (Unix.gethostname ()));
                ("home", `String (Option.value ~default:"" (Sys.getenv_opt "HOME")));
                ("daemon", `Bool (Option.is_some socket));
                ("repository", Recent.branch_to_json checkout.branch);
                ("model", Model_status.to_json (Model_status.read ~project:root));
                ("environment", Model_status.environment ());
                ("version", `String Release.version);
                ( "missing",
                  let on_path program =
                    List.find_map
                      (fun folder -> let path = Filename.concat folder program in if folder <> "" && Sys.file_exists path then Some path else None)
                      (String.split_on_char ':' (Option.value ~default:"" (Sys.getenv_opt "PATH")))
                  in
                  `List
                    (List.filter_map
                       (fun (tool, needed_for, found) ->
                         Option.fold ~none:(Some (`Assoc [ ("tool", `String tool); ("for", `String needed_for) ])) ~some:(fun _ -> None) found)
                       [
                         ("git", "projects and their history", on_path "git");
                         ("claude", "Claude Code as the agents' model", on_path "claude");
                         ("Chrome", "the widget maker's design review", Design.Browser.chrome ());
                         ("node", "JavaScript and TypeScript projects", on_path "node");
                         ("opam", "OCaml projects", on_path "opam");
                       ]) );
              ]));
      tool "recent"
        "The projects this machine's daemon knows, most recently worked on first: folder, branch, when TeaIDE last wrote its log, \
         whether its core runs, its agents at work, what waits for the person, and the model it names."
        Reads [] [] (fun _ ->
          let registry = registry () in
          let ask request =
            Option.fold ~none:Lwt.return_none
              ~some:(fun socket ->
                Lwt.pick [ Lwt.map Result.to_option (Client.request ~socket request); Lwt.map (fun () -> None) (Lwt_unix.sleep 2.) ])
              socket
          in
          let* listed = ask Projects in
          let states =
            Option.fold ~none:[]
              ~some:(fun json ->
                List.filter_map
                  (fun row ->
                    match (Yojson.Safe.Util.member "id" row, Yojson.Safe.Util.member "state" row) with
                    | `String id, `String state -> Some (id, state)
                    | _ -> None)
                  (match Yojson.Safe.Util.member "projects" json with `List rows -> rows | _ -> []))
              listed
          in
          let* facts =
            Lwt_list.map_p
              (fun (entry : Registry.entry) ->
                let rows tool key =
                  Lwt.map
                    (Option.map (fun json -> match Yojson.Safe.Util.member key json with `List rows -> rows | _ -> []))
                    (ask (Call { project = entry.id; integration = "agents"; tool; arguments = `Assoc [] }))
                in
                let state = List.assoc_opt entry.id states in
                let* running, waiting =
                  match state with
                  | Some "running" ->
                      let* agents = rows "agents" "agents" and* waiting = rows "waiting" "waiting" in
                      Lwt.return
                        ( Option.map (fun agents -> `Int (List.length (List.filter (fun agent -> Yojson.Safe.Util.member "state" agent = `String "running") agents))) agents,
                          Option.map
                            (fun waiting ->
                              `List
                                (List.map
                                   (fun row -> `Assoc [ ("kind", Yojson.Safe.Util.member "waiting" row); ("title", Yojson.Safe.Util.member "title" row) ])
                                   waiting))
                            waiting )
                  | Some _ | None -> Lwt.return (None, None)
                in
                Lwt.return (entry.folder.real, (entry.id, state, running, waiting)))
              registry
          in
          let known key = Option.fold ~none:[] ~some:(fun value -> [ (key, value) ]) in
          Lwt.return_ok
            (`Assoc
              [
                ("now", `Float (Unix.gettimeofday ()));
                ( "projects",
                  `List
                    (List.filter_map
                       (fun (recent : Recent.t) ->
                         Option.map
                           (fun (id, state, running, waiting) ->
                             `Assoc
                               ([
                                  ("id", `String id);
                                  ("path", `String recent.path);
                                  ("name", `String recent.name);
                                  ("branch", Recent.branch_to_json recent.branch);
                                  ("active", match recent.activity with Recent.Last time -> `Float time | Never -> `Null);
                                  ("state", Option.fold ~none:`Null ~some:(fun state -> `String state) state);
                                  ("model", Model_status.to_json (Model_status.read ~project:recent.path));
                                ]
                               @ known "running" running @ known "waiting" waiting))
                           (List.assoc_opt recent.path facts))
                       (Recent.order (List.map (fun (entry : Registry.entry) -> Recent.read entry.folder.real) registry))) );
              ]));
      tool "find_project"
        "Finds git repositories and TeaIDE projects whose folder name, or the repository name of their origin remote, matches a name or a glob in any case: among the projects TeaIDE knows, or under one folder. Answers each one's path, branch and remote, and where it looked."
        Reads
        [ ("name", "The project's name, or a glob such as sql*."); ("under", "A folder to look under, a few levels deep; ~ is the home folder. The projects TeaIDE knows, then the home folder, when left out.") ]
        [ "name" ] (looked "find_project");
      tool "folders" "The folders inside one: each one's name, path and whether it is a git repository or a TeaIDE project already."
        Reads
        [ ("path", "A folder; ~ is the home folder. The home folder when left out.") ]
        [] (looked "folders");
      tool "command" "Runs one shell command line on this computer from the home folder, for at most 20 seconds, and answers its exit code and output. A line that may change anything runs only after the person allows it."
        Changes [ ("line", "The command line.") ] [ "line" ] (looked "command");
      tool "ask_person"
        "Asks the person a question in this chat and answers with what they write back, for what only they know, such as where a project is. Only an agent's call asks."
        Reads [ ("question", "The question, in the person's language.") ] [ "question" ] (looked "ask_person");
      tool "open_project" "Opens a folder on this computer as a project in this window: its chats join the list."
        Changes [ ("path", "The folder; ~ is the home folder.") ] [ "path" ] (looked "open_project");
      tool "move_chat"
        "Moves the chat you work for into a project, when the person's request is about that project's files: the chat is listed there from now on, and the request goes on in that project's checkout in a turn of its own. Use it once, before you work on the files; do nothing more after it. A general question needs no project: answer it and do not move the chat."
        Changes
        [ ("project", "A project TeaIDE lists, by its name, or its folder; ~ is the home folder. Find or open it first when TeaIDE does not list it.") ]
        [ "project" ] (looked "move_chat");
      tool "start_work"
        "Starts work on the person's request in this chat: agents plan it, change files, run commands, and find, open or clone projects. Use it when the request needs more than reading and answering, and only then; a question, or text to write, needs no work. The work goes on in a turn of its own: after this call, end your turn with one short sentence."
        Changes
        [ ("work", "\"new\" (the default) starts new work; \"same\" goes on with this chat's last work and its files, such as changing a widget it made.") ]
        [] (looked "start_work");
      tool "chat_worktree"
        "Moves the chat you work for into a new worktree of its project, made from base (a branch; origin/<branch> fetches it \
         first; the project's default branch when left out), named after the chat when name is left out. Use it when the person \
         asks for a fresh worktree or branch to work in; then the request goes on there."
        Changes
        [
          ("base", "The branch the worktree starts from, such as origin/master; the project's default branch when left out.");
          ("name", "The new branch and worktree's name; named after the chat when left out.");
        ]
        [] (looked "chat_worktree");
      tool "remove_worktree"
        "Removes a worktree of the project the chat you work for is in, when the person asks for it: git worktree remove, with \
         the person's own git, outside your sandbox. Your shell cannot do this: it runs in a copy, and what it changes outside \
         the project's files is thrown away. The main folder, TeaIDE's own worktrees for running work, a worktree another chat \
         is in, and one with uncommitted changes stay; the answer says why. When this chat is in the worktree, the chat moves \
         to the main folder first. Its branch stays. Find the worktrees with git worktree list."
        Changes [ ("path", "The worktree's folder, as git worktree list shows it; ~ is the home folder.") ] [ "path" ] (looked "remove_worktree");
      tool "clone_project"
        "Clones a git repository with the person's own git and credentials into a new folder of their projects folder, named after the repository (with -2, -3… when it is taken), then opens it as a project in this window. TeaIDE asks the person before it clones."
        Changes [ ("url", "The repository: an https or ssh URL.") ] [ "url" ] (looked "clone_project");
      tool "clone"
        "Clones a git repository into a new folder with the person's own git and credentials (the folder's name with -2, -3… when it is taken), then opens it as a project."
        Changes
        [ ("url", "The repository: an https or ssh URL, or a local path."); ("folder", "The new folder; ~ is the home folder.") ]
        [ "url"; "folder" ]
        (fun arguments -> needed "url" arguments (fun url -> needed "folder" arguments (fun folder -> cloned url (expand folder))));
      tool "init_repository"
        "Makes this project a git repository: git init, a .gitignore for dependencies, build output and secrets when the folder \
         has none, TeaIDE's own state kept out of git, and a first commit of every file git does not ignore, so agents have a \
         commit to branch from."
        Changes [] [] (fun _ ->
          let step name arguments next =
            Lwt.bind (run_git root arguments) (function
              | Ok () -> next ()
              | Error report -> Lwt.return_error (Control.failure "git_failed" [ ("step", `String name); ("report", `String report) ]))
          in
          match (room, (Recent.read root).branch) with
          | Launcher _, _ -> Lwt.return_error (Control.failure "no_project" [])
          | Project, (On _ | Detached _) -> Lwt.return_error (Control.failure "already_a_repository" [ ("path", `String root) ])
          | Project, (Unborn _ | No_repository) ->
              step "init" [ "init" ] (fun () ->
                  Result.fold
                    ~error:(fun (`Local_state report | `Project_ignores report) ->
                      Lwt.return_error (Control.failure "git_failed" [ ("step", `String "ignore"); ("report", `String report) ]))
                    ~ok:(fun () ->
                      step "add" [ "add"; "-A" ] (fun () ->
                          step "commit" [ "commit"; "--allow-empty"; "-m"; "Start the repository" ] (fun () ->
                              Lwt.return_ok (`Assoc [ ("repository", Recent.branch_to_json (Recent.read root).branch) ]))))
                    (Result.bind (Project_ignores.write_if_missing ~project:root) (fun () -> Local_state.keep_out_of_git ~project:root))));
      tool "suggestions"
        "Goals this project's repository suggests, at most three: a failing test of the latest run, then marker comments (FIXME, TODO, \
         HACK, XXX) in tracked files, each with where it was found."
        Reads [] [] (fun _ ->
          let* grepped =
            git root
              [
                "grep"; "-n"; "-I"; "-w"; "-E"; "TODO|FIXME|HACK|XXX"; "--"; "."; ":(exclude)*.min.*"; ":(exclude)*.lock"; ":(exclude)*lock.json";
                ":(exclude)*lock.yaml"; ":(exclude)vendor/**"; ":(exclude)node_modules/**"; ":(exclude)dist/**"; ":(exclude)_build/**";
              ]
          in
          let* tests = Integration.Hub.call hub ~integration:"tests" ~tool:"tests_results" (`Assoc [ ("run", `String "latest") ]) in
          let failing =
            Result.fold
              ~error:(fun _ -> [])
              ~ok:(fun json ->
                List.filter_map
                  (fun result ->
                    let field key = match Yojson.Safe.Util.member key result with `String value -> Some value | _ -> None in
                    match (field "status", field "name") with
                    | Some "failed", Some test -> Some (Suggestion.Failing { test; path = field "path"; message = Option.value ~default:"" (field "message") })
                    | _ -> None)
                  (match Yojson.Safe.Util.member "results" json with `List results -> results | _ -> []))
              tests
          in
          let markers = List.filter_map Suggestion.marker_of_grep (List.filteri (fun at _ -> at < 2000) (lines grepped)) in
          Lwt.return_ok (`Assoc [ ("suggestions", `List (List.map Suggestion.to_json (Suggestion.derive (failing @ markers)))) ]));
      tool "hosts" "This machine and every remote host it connects to over ssh, with each one's connection state." Reads [] [] (fun _ ->
          let* answered =
            Option.fold
              ~none:(Lwt.return_error (Control.failure "no_daemon" []))
              ~some:(fun socket -> Client.request ~socket Hosts)
              socket
          in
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
        (fun arguments -> needed "folder" arguments (fun folder -> open_folder ?host:(text "host" arguments) folder));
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
              | Ok target -> (
                  match Option.map Remote_home.parse (text "remote_home" arguments) with
                  | Some (Error (`Remote_home (Remote_home.Unsafe found))) -> Lwt.return_error (Control.failure "unsafe_remote_home" [ ("remote_home", `String found) ])
                  | (None | Some (Ok _)) as home ->
                  daemon
                    (Connect
                       {
                         target;
                         config = None;
                         home = Option.map Result.get_ok home;
                         trust = (match text "accept_new" arguments with Some ("yes" | "true") -> Accept_new | Some _ | None -> Known_hosts);
                         jump = [];
                         env = [];
                       }))));
      tool "disconnect" "Drops the ssh connection to a host; its daemon and agents keep running there." Changes [ ("host", "The host's id or name.") ] [ "host" ]
        (fun arguments -> needed "host" arguments (fun host -> daemon (Disconnect { host })));
    ]
