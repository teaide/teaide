open Lwt.Syntax
open Jsonkit.Primitives
open Derived.Lenient

(** What one worktree is for, as its branch tells: the person's checkout, a goal's, an agent's of a goal, or another. *)
type role = Main | Of_goal of string | Of_agent of { goal : string; agent : string } | Other

type room = Launcher of { started_in : string } | Project

(** Why a call did nothing, with what its code needs beside it. *)
type refusal = {
  code : Fault.Code.t;
  name : string option; [@option] [@drop_default]
  path : string option; [@option] [@drop_default]
  url : string option; [@option] [@drop_default]
  line : string option; [@option] [@drop_default]
  step : string option; [@option] [@drop_default]
  argument : string option; [@option] [@drop_default]
  remote_home : string option; [@option] [@drop_default]
  report : string option; [@option] [@drop_default]
  fix : string option; [@option] [@drop_default]
}
[@@deriving to_json, make]

type on_host = { host : string option [@option] [@description "A connected host's id or name; this machine when left out."] } [@@deriving json, jsonschema]

type of_project = {
  project : string option; [@option] [@description "A project id or folder; this project when left out."]
  host : string option; [@option] [@description "A connected host's id or name; this machine when left out."]
}
[@@deriving json, jsonschema]

type of_thread = {
  thread : Derived.Words.t; [@description "The thread's id."]
  project : string option; [@option] [@description "A project id or folder; this project when left out."]
  host : string option; [@option] [@description "A connected host's id or name; this machine when left out."]
}
[@@deriving json, jsonschema]

type closing = {
  project : Derived.Words.t; [@description "A project id or folder."]
  host : string option; [@option] [@description "A connected host's id or name; this machine when left out."]
}
[@@deriving json, jsonschema]

type cloning = {
  url : Derived.Words.t; [@description "The repository: an https or ssh URL, or a local path."]
  folder : Derived.Words.t; [@description "The new folder; ~ is the home folder."]
}
[@@deriving json, jsonschema]

type connecting = {
  target : Derived.Words.t; [@description "user@host, user@host:port, or an alias from the ssh config."]
  accept_new : Cli.accept_new option; [@option] [@description "yes to trust a host key never seen before (ssh's accept-new)."]
  remote_home : string option; [@option] [@description "Where TeaIDE lives on the host, relative to its home folder; .teaide by default."]
}
[@@deriving json, jsonschema]

type looking = {
  host : Derived.Words.t; [@description "The host's id or name."]
  under : string option; [@option] [@description "The folder to look in, as the host names it; its home folder by default."]
}
[@@deriving json, jsonschema]

type disconnecting = { host : Derived.Words.t [@description "The host's id or name."] } [@@deriving json, jsonschema]
type change = { status : string; path : string } [@@deriving to_json]
type kind = Main_checkout [@name "main"] | Goal_tree [@name "goal"] | Agent_tree [@name "agent"] | Other_tree [@name "other"] [@@deriving to_json] [@@compact_variants]

(** Whether git told what changed in a worktree before the wait was over. *)
type telling = Told [@name "told"] | Too_slow [@name "too_slow"] [@@deriving to_json] [@@compact_variants]

(** A worktree with the threads, the goal and the agents the agents integration tells of it; a goal or an agent it no longer
    knows is null. *)
type worktree = {
  path : string;
  relative : string;
  branch : string option;
  head : string;
  changes : change list;
  told : telling;  (** Whether git told the changes in time. *)
  threads : Derived.Foreign.t;
  kind : kind;
  goal : Derived.Foreign.t option; [@option] [@drop_default]
  agents : Derived.Foreign.t list option; [@option] [@drop_default]
  agent : Derived.Foreign.t option; [@option] [@drop_default]
}
[@@deriving to_json]

type hosted_project = { id : string option; path : string } [@@deriving to_json]
type threads = Supported [@name "supported"] | Unsupported [@name "unsupported"] [@@deriving to_json] [@@compact_variants]
type worktrees = { project : hosted_project; threads : threads; worktrees : worktree list } [@@deriving to_json]
type found = { path : string; name : string; branch : Recent.branch; remote : string option } [@@deriving to_json]
type searched = { searched : string list; projects : found list } [@@deriving to_json]
type folder_kind = A_project [@name "project"] | A_repository [@name "repository"] | A_folder [@name "folder"] [@@deriving to_json] [@@compact_variants]
type folder = { name : string; path : string; kind : folder_kind; branch : Recent.branch; changed : float } [@@deriving to_json]
type changed = { path : string; changes : int } [@@deriving to_json]
type folder_changes = { path : string; repositories : changed list } [@@deriving to_json]

(** Whether a folder's files were all counted, or the count stopped at its limit. *)
type extent = Whole [@name "whole"] | Partial [@name "partial"] [@@deriving to_json] [@@compact_variants]

type written = { language : Linguist.t; bytes : int } [@@deriving to_json]
type commit = { subject : string; time : float } [@@deriving to_json]
type readme = { name : string; lines : string list } [@@deriving to_json]

type preview = {
  path : string;
  name : string;
  branch : Recent.branch;
  changes : int option; [@option] [@drop_default]
  commit : commit option; [@option] [@drop_default]
  languages : written list;
  files : int;
  bytes : int;
  extent : extent;
  chats : int;
  readme : readme option; [@option] [@drop_default]
}
[@@deriving to_json]
type folders = { path : string; folders : folder list } [@@deriving to_json]
type ran = { line : string; code : int; output : string } [@@deriving to_json]
type missing = { tool : string; used_for : string [@key "for"] } [@@deriving to_json]
type room_kind = A_launcher [@name "launcher"] | An_open_project [@name "project"] [@@deriving to_json] [@@compact_variants]

type here = {
  kind : room_kind;
  started_in : string option;
  project : string option;
  path : string;
  name : string;
  machine : string;
  home : string;
  daemon : bool;
  repository : Recent.branch;
  model : Model_status.t;
  environment : Model_status.environment;
  version : string;
  missing : missing list;
}
[@@deriving to_json]

type waiting = { kind : Derived.Foreign.t; title : Derived.Foreign.t } [@@deriving to_json]

(** A project the daemon knows; what runs and waits in it is told only while its core runs. *)
type known = {
  id : string;
  path : string;
  name : string;
  branch : Recent.branch;
  active : float option;
  state : string option;
  model : Model_status.t;
  running : int option; [@option] [@drop_default]
  waiting : waiting list option; [@option] [@drop_default]
}
[@@deriving to_json]

type recent = { now : float; projects : known list } [@@deriving to_json]
type initialized = { repository : Recent.branch } [@@deriving to_json]
type suggestions = { suggestions : Suggestion.t list } [@@deriving to_json]
type machine = { id : string; name : string; state : string } [@@deriving to_json]
type hosts = { hosts : Derived.Foreign.t list } [@@deriving to_json]

(** What a tool of the agents or tests integration answers, or the daemon, by the lists read here: their rows are passed on. *)
type listed = {
  goals : Derived.Foreign.t list option; [@option]
  agents : Derived.Foreign.t list option; [@option]
  waiting : Derived.Foreign.t list option; [@option]
  threads : Derived.Foreign.t option; [@option]
  projects : Derived.Foreign.t list option; [@option]
  results : Derived.Foreign.t list option; [@option]
  hosts : Derived.Foreign.t list option; [@option]
  commands : Derived.Foreign.t list option; [@option]
}
[@@deriving of_json]

(** A row of such a list, by the fields read here. *)
type row = {
  id : string option; [@option]
  goal : string option; [@option]
  state : string option; [@option]
  waiting : Derived.Foreign.t option; [@option]
  title : Derived.Foreign.t option; [@option]
  status : string option; [@option]
  name : string option; [@option]
  path : string option; [@option]
  message : string option; [@option]
  line : string option; [@option]
  code : int option; [@option]
  output : string option; [@option]
}
[@@deriving of_json]

type threads_of = { worktree : string; state : string } [@@deriving to_json]
type run_of = { run : string } [@@deriving to_json]
type thread_of = { thread : string } [@@deriving to_json]

type permission = {
  asker : Protocol.capability_asker;
  left : unit -> unit Lwt.t;
  ask : granted:unit Lwt.t -> string -> Protocol.grant Lwt.t;
}

type settled = Opened | Kept_closed

let project_permission = Lwt.new_key ()

let with_project_permission permission run = Lwt.with_value project_permission (Some permission) run

let integration = "node"

let host ?(allow_projects = fun _ -> Lwt.return Protocol.Deny) hub ~project ~room =
  let refused refusal = Lwt.return_error (refusal_to_json refusal :> Yojson.Safe.t) in
  let lists json =
    Result.value ~default:{ goals = None; agents = None; waiting = None; threads = None; projects = None; results = None; hosts = None; commands = None } (Derived.read listed_of_json json)
  in
  let row json =
    Result.value
      ~default:{ id = None; goal = None; state = None; waiting = None; title = None; status = None; name = None; path = None; message = None; line = None; code = None; output = None }
      (Derived.Foreign.read row_of_json json)
  in
  let socket =
    match room with
    | Project -> Option.bind (Sys.getenv_opt "TEAIDE_DAEMON_SOCKET") (function "" -> None | path -> Some path)
    | Launcher _ -> Some (Home.socket (Home.resolve ()))
  in
  let id = Sys.getenv_opt "TEAIDE_PROJECT_ID" in
  let root = try Unix.realpath project with Unix.Unix_error _ -> project in
  let registry () = Registry.entries (Registry.saved (Home.registry (Home.resolve ()))) in
  let daemon ?host request =
    Option.fold
      ~none:(refused (make_refusal ~code:No_daemon ~fix:"start this project with teaide open, so the daemon runs it" ()))
      ~some:(fun socket ->
        let* answered = Client.request ~socket ?host request in
        match (answered, room) with
        | Error failure, Launcher _ when Fault.code failure = Some Daemon_unreachable ->
            let* started = Daemon.start (Home.resolve ()) ~executable:Sys.executable_name in
            Result.fold ~ok:(fun _ -> Client.request ~socket ?host request) ~error:Lwt.return_error started
        | answered, (Launcher _ | Project) -> Lwt.return answered)
      socket
  in
  let over host answered =
    Lwt.map
      (Result.map_error (fun error ->
           match (Failure.of_json ~host error, Fault.read error) with
           | Refused _, _ | _, None -> error
           | failure, Some fault -> Fault.json { fault with text = Some (Failure.explained failure) }))
      answered
  in
  let open_folder ?host folder =
    match (socket, host) with
    | None, (None | Some "local") ->
        let home = Home.resolve () in
        let request () = Client.request ~socket:(Home.socket home) (Open { folder }) in
        let* answered = request () in
        (match answered with
        | Error failure when Fault.code failure = Some Daemon_unreachable ->
            let* started = Daemon.start home ~executable:Sys.executable_name in
            Result.fold ~ok:(fun _ -> request ()) ~error:Lwt.return_error started
        | _ -> Lwt.return answered)
    | _, None -> daemon (Open { folder })
    | _, Some host -> over host (daemon ~host (Open { folder }))
  in
  let git cwd arguments =
    Lwt.catch
      (fun () -> Lwt.map (function Ok { Git_program.status = Unix.WEXITED 0; out; _ } -> out | Ok _ | Error (`Git_program _) -> "") (Git_program.run ~cwd arguments))
      (function Lwt.Canceled as stopped -> Lwt.fail stopped | _ -> Lwt.return "")
  in
  let run_git cwd arguments =
    Lwt.catch
      (fun () ->
        Lwt.map
          (function
            | Ok { Git_program.status = Unix.WEXITED 0; _ } -> Ok ()
            | Ok { err; _ } -> Error (String.trim err)
            | Error (`Git_program missing) -> Error (Git_program.explained missing))
          (Git_program.run ~cwd ~env:[ ("GIT_TERMINAL_PROMPT", "0") ] arguments))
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
      (function Ok json -> Option.value ~default:[] (key (lists json)) | Error _ -> [])
      (Integration.Hub.call hub ~integration:"agents" ~tool Derived.no_fields)
  in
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
    let* goals = rows "goals" (fun listed -> listed.goals) and* agents = rows "agents" (fun listed -> listed.agents) in
    let* main_head = Lwt.map String.trim (git root [ "rev-parse"; "HEAD" ]) in
    let threads = Integration.Hub.tool hub ~integration:"agents" ~tool:"threads" in
    let reading = Lwt_pool.create 4 Lwt.return in
    let* entries =
      Lwt_list.map_p
        (fun block ->
          let path = Option.value ~default:"" (List.find_map (function "worktree", path -> Some path | _ -> None) block) in
          let path = try Unix.realpath path with Unix.Unix_error _ -> path in
          let branch = Option.map (fun ref -> if String.starts_with ~prefix:"refs/heads/" ref then String.sub ref 11 (String.length ref - 11) else ref) (List.find_map (function "branch", ref -> Some ref | _ -> None) block) in
          let role = role path branch in
          let read () =
            let* base = match role with Main -> Lwt.return "HEAD" | Of_goal _ | Of_agent _ | Other -> Lwt.map String.trim (git path [ "merge-base"; "HEAD"; main_head ]) in
            let+ diff = git path [ "diff"; "--name-status"; (match base with "" -> "HEAD" | base -> base) ] and+ status = git path [ "status"; "--porcelain" ] in
            (diff, status, Told)
          in
          let* diff, status, telling = Duration.timeout (Duration.of_seconds 2.) ~late:("", "", Too_slow) (Lwt_pool.use reading read) in
          let changes =
            List.filter_map
              (fun line -> match String.split_on_char '\t' line with [ state; file ] -> Some { status = state; path = file } | _ -> None)
              (lines diff)
            @ List.filter_map
                (fun line -> if String.starts_with ~prefix:"?? " line then Some { status = "?"; path = String.sub line 3 (String.length line - 3) } else None)
                (lines status)
          in
          let relative =
            if path = root then "" else if String.starts_with ~prefix:(root ^ "/") path then String.sub path (String.length root + 1) (String.length path - String.length root - 1) else path
          in
          let* thread_list =
            match threads with
            | Ok _ ->
                Lwt.map
                  (function Ok json -> Option.value ~default:(Derived.Foreign.Foreign `Null) (lists json).threads | Error _ -> Foreign `Null)
                  (Integration.Hub.call hub ~integration:"agents" ~tool:"threads"
                     (threads_of_to_json { worktree = (match relative with "" -> "." | relative -> relative); state = "all" } :> Yojson.Safe.t))
            | Error _ -> Lwt.return (Derived.Foreign.Foreign `Null)
          in
          let told key rows = Some (Option.value ~default:(Derived.Foreign.Foreign `Null) (List.find_opt (fun found -> (row found).id = Some key) rows)) in
          let kind, goal, agents, agent =
            match role with
            | Main -> (Main_checkout, None, None, None)
            | Other -> (Other_tree, None, None, None)
            | Of_goal goal ->
                (Goal_tree, told goal goals, Some (List.filter (fun agent -> (row agent).goal = Some goal) agents), None)
            | Of_agent { goal; agent } -> (Agent_tree, told goal goals, None, told agent agents)
          in
          Lwt.return
            {
              path;
              relative;
              branch;
              head = Option.value ~default:"" (List.find_map (function "HEAD", head -> Some head | _ -> None) block);
              changes = List.filteri (fun at _ -> at < 300) changes;
              told = telling;
              threads = thread_list;
              kind;
              goal;
              agents;
              agent;
            })
        blocks
    in
    Lwt.return_ok
      (worktrees_to_json
         { project = { id; path = root }; threads = (match threads with Ok _ -> Supported | Error _ -> Unsupported); worktrees = entries }
        :> Yojson.Safe.t)
  in
  let cloned url wanted =
    let taken path = Sys.file_exists path && ((not (Sys.is_directory path)) || Sys.readdir path <> [||]) in
    match List.find_opt (fun path -> not (taken path)) (wanted :: List.init 98 (fun at -> Printf.sprintf "%s-%d" wanted (at + 2))) with
    | None -> refused (make_refusal ~code:Folder_not_empty ~path:wanted ())
    | Some folder ->
        let* () = Lwt.catch (fun () -> Lwt_unix.mkdir (Filename.dirname folder) 0o755) (fun _ -> Lwt.return_unit) in
        let* cloned = run_git (Filename.dirname folder) [ "clone"; "--"; url; folder ] in
        Result.fold
          ~error:(fun report -> refused (make_refusal ~code:Clone_failed ~url ~report ()))
          ~ok:(fun () -> daemon (Open { folder }))
          cloned
  in
  let hidden name = match String.starts_with ~prefix:"." name with true -> `Hidden | false -> `Shown in
  let changes_in path =
    Lwt.catch
      (fun () ->
        Lwt.map
          (function
            | Ok { Git_program.status = Unix.WEXITED 0; out; _ } -> Some (List.length (lines out))
            | Ok _ | Error (`Git_program _) -> None)
          (Git_program.run ~cwd:path ~env:[ ("GIT_OPTIONAL_LOCKS", "0") ] [ "status"; "--porcelain" ]))
      (fun _ -> Lwt.return_none)
  in
  let previewed path =
    let branch = (Recent.read path).branch in
    let repository = match branch with On _ | Detached _ | Unborn _ -> `Repository | No_repository -> `Plain in
    let* tracked =
      match repository with
      | `Repository -> Lwt.map (fun out -> List.filter (fun file -> String.length file > 0) (String.split_on_char '\000' out)) (git path [ "ls-files"; "-z" ])
      | `Plain -> Lwt.return []
    in
    let walked, extent =
      match tracked with
      | _ :: _ -> (tracked, Whole)
      | [] ->
          let rec walk (found, left) relative =
            match Sys.readdir (Option.fold ~none:path ~some:(Filename.concat path) relative) with
            | exception Sys_error _ -> (found, left)
            | names ->
                Array.fold_left
                  (fun (found, left) name ->
                    let inner = Option.fold ~none:name ~some:(fun relative -> Filename.concat relative name) relative in
                    match (left, hidden name, Sys.is_directory (Filename.concat path inner)) with
                    | 0, _, _ | _, `Hidden, _ -> (found, left)
                    | _, `Shown, true -> walk (found, left) (Some inner)
                    | _, `Shown, false -> (inner :: found, left - 1)
                    | exception Sys_error _ -> (found, left))
                  (found, left) names
          in
          let found, left = walk ([], 20_000) None in
          (found, match left with 0 -> Partial | _ -> Whole)
    in
    let sized = List.filter_map (fun file -> match Unix.lstat (Filename.concat path file) with { Unix.st_size; _ } -> Some (file, st_size) | exception Unix.Unix_error _ -> None) walked in
    let languages =
      List.filteri
        (fun at _ -> at < 6)
        (List.sort
           (fun (left : written) right -> Int.compare right.bytes left.bytes)
           (List.map
              (fun (language, bytes) -> { language; bytes })
              (List.fold_left
                 (fun sums (file, size) ->
                   Option.fold ~none:sums
                     ~some:(fun language -> (language, size + Option.value ~default:0 (List.assoc_opt language sums)) :: List.remove_assoc language sums)
                     (Linguist.of_path file))
                 [] sized)))
    in
    let* changes = match repository with `Repository -> changes_in path | `Plain -> Lwt.return_none in
    let* commit =
      match branch with
      | On _ | Detached _ ->
          Lwt.map
            (fun out ->
              match String.index_opt out '\n' with
              | Some at -> Option.map (fun time -> { time; subject = String.trim (String.sub out (at + 1) (String.length out - at - 1)) }) (Float.of_string_opt (String.sub out 0 at))
              | None -> None)
            (git path [ "log"; "-1"; "--format=%ct%n%s" ])
      | Unborn _ | No_repository -> Lwt.return_none
    in
    let readme =
      Option.bind
        (match Sys.readdir path with exception Sys_error _ -> None | names -> Linguist.readme (Array.to_list names))
        (fun name ->
          match In_channel.with_open_bin (Filename.concat path name) (fun channel -> List.filteri (fun at _ -> at < 8) (In_channel.input_lines channel)) with
          | exception Sys_error _ -> None
          | read -> Some { name; lines = List.rev (List.drop_while (fun line -> String.length (String.trim line) = 0) (List.rev read)) })
    in
    Lwt.return_ok
      (preview_to_json
         {
           path;
           name = Filename.basename path;
           branch;
           changes;
           commit;
           languages;
           files = List.length sized;
           bytes = List.fold_left (fun sum (_, size) -> sum + size) 0 sized;
           extent;
           chats = Chat.Store.conversations ~home:path;
           readme;
         }
        :> Yojson.Safe.t)
  in
  let approvals = Hashtbl.create 4 and waits = Hashtbl.create 4 in
  let rec looked tried asked ~given =
    let scope =
      match Projects.Lookup.reach asked with
      | Discovery -> Projects.Scope.discovery ()
      | Scoped -> Projects.Scope.of_environment ()
    in
    let current = match room with Project -> [ root ] | Launcher _ -> [] in
    let known = lazy (current @ List.map (fun (entry : Registry.entry) -> entry.folder.real) (registry ())) in
    let access folder =
      match (scope, Lwt.get project_permission) with
      | Projects.Scope.Person _, Some _ -> Option.fold ~none:`Ask ~some:(fun _ -> `Granted) (Projects.Project.permitted ~general:(Home.launcher (Home.resolve ())) ~known:(Lazy.force known) folder)
      | _ -> `Granted
    in
    let offered paths =
      List.filter
        (fun folder -> not (List.mem folder !tried) && Option.is_none (Projects.Scope.place scope (Projects.Scope.path folder)))
        (List.filter paths (Projects.Scope.approvable ()))
    in
    let allowed folder =
      let path = Projects.Scope.path folder in
      tried := folder :: !tried;
      let permission = Lwt.get project_permission in
      let asker = Option.map (fun { asker; _ } -> asker) permission in
      let settle answer asker =
        Option.iter
          (fun (_, settled) ->
            Hashtbl.remove waits (path, asker);
            Lwt.wakeup_later settled answer)
          (Hashtbl.find_opt waits (path, asker))
      in
      let heard event =
        let after, verdict = Approvals.step (Option.value ~default:Approvals.fresh (Hashtbl.find_opt approvals path)) event in
        Hashtbl.replace approvals path after;
        (match verdict with
        | Approvals.Let_in askers -> List.iter (settle Opened) askers
        | Turn_away asker -> settle Kept_closed asker
        | Ask | Join | Nothing -> ());
        verdict
      in
      let asked_person () =
        let answer, settled = Lwt.wait () in
        Hashtbl.replace waits (path, asker) (answer, settled);
        let granted = Lwt.bind answer (function Opened -> Lwt.return_unit | Kept_closed -> fst (Lwt.wait ())) in
        let replied =
          Option.fold
            ~none:(fun () -> allow_projects path)
            ~some:(fun { left; ask; _ } () -> Lwt.pick [ ask ~granted path; Lwt.map (fun () -> Protocol.Deny) (Lwt.protected (left ())) ])
            permission
        in
        Lwt.async (fun () ->
            let+ grant = Lwt.catch replied (fun _ -> Lwt.return Protocol.Deny) in
            match grant with
            | Once | Always ->
                Projects.Scope.approve folder;
                ignore (heard Allowed)
            | Deny | Grant_revoked -> ignore (heard (Declined asker)));
        answer
      in
      let wanted () =
        match heard (Wants asker) with
        | Ask -> asked_person ()
        | Join | Let_in _ | Turn_away _ | Nothing -> Option.fold ~none:(Lwt.return Kept_closed) ~some:fst (Hashtbl.find_opt waits (path, asker))
      in
      let answer = Option.fold ~none:wanted ~some:(fun _ () -> Lwt.return Opened) (Projects.Scope.permitted ~known:[] folder) () in
      Lwt.map (function Opened -> `Allowed | Kept_closed -> `Declined) (Lwt.protected answer)
    in
    let only_agents code fix = refused (make_refusal ~code ~fix ()) in
    match Projects.Lookup.resolved scope ~projects:(Projects.Lookup.projects ()) asked with
    | Error (Outside path) -> (
        let candidates =
          match Projects.Lookup.reach asked with
          | Discovery ->
              offered (fun folder ->
                  let eligible = Projects.Scope.Scratch { roots = [ Projects.Scope.path folder ] } in
                  not (String.starts_with ~prefix:"~" path) && Option.is_some (Projects.Scope.place eligible path))
          | Scoped -> []
        in
        match candidates with
        | folder :: _ ->
            let* answer = allowed folder in
            (match answer with
            | `Allowed -> looked tried asked ~given
            | `Declined -> refused (make_refusal ~code:Project_access_declined ~path ()))
        | [] ->
            refused (make_refusal ~code:Outside_search_roots ~path ~fix:"Ask the person in this chat for a folder TeaIDE can access." ()))
    | Error (Not_a_folder path) -> refused (make_refusal ~code:Not_a_folder ~path ())
    | Error (Not_a_name name) -> refused (make_refusal ~code:Not_a_name ~name ())
    | Error (Not_a_pull name) -> refused (make_refusal ~code:Not_a_pull ~name ())
    | Error No_helper | Error (Crowd _) | Ok (Help _) -> only_agents Only_agents_help "an agent's call starts helpers in the chat it works for"
    | Error (Not_a_branch name) -> refused (make_refusal ~code:Not_a_branch ~name ())
    | Ok (Listing folder | Preview folder | Changes folder | Open folder | Find { under = Some folder; _ }) when access folder = `Ask ->
        let* answer = allowed folder in
        (match answer with
        | `Allowed -> looked tried asked ~given
        | `Declined -> refused (make_refusal ~code:Project_access_declined ~path:(Projects.Scope.path folder) ()))
    | Ok (Find { name; under }) ->
        let reached paths = List.filter_map (fun path -> Option.map Projects.Scope.path (Projects.Scope.place scope path)) paths in
        let known = reached (Lazy.force known) in
        let matched = Discovery.named ~roots:(List.map (fun path -> (path, 0)) known) name in
        let searched, pending =
          match (under, scope, Lwt.get project_permission) with
          | Some place, _, _ -> ([ place ], [])
          | None, Projects.Scope.Person _, Some _ ->
              let granted = Projects.Scope.grants () in
              let home, pending = List.partition (fun folder -> access folder = `Granted) (Projects.Scope.starts scope) in
              (List.sort_uniq compare (granted @ home), pending)
          | None, _, _ -> (Projects.Scope.starts scope, [])
        in
        let* paths, within =
          match (matched, under) with
          | _ :: _, None -> Lwt.return (matched, [])
          | [], _ | _ :: _, Some _ ->
              Lwt.map
                (fun found -> (reached found, List.map Projects.Scope.path searched))
                (Lwt_preemptive.detach (Discovery.named ~roots:(List.map (fun place -> (Projects.Scope.path place, 4)) searched)) name)
        in
        let extra =
          match (paths, under) with
          | [], None -> pending @ offered (fun _ -> true)
          | _ -> []
        in
        let rec asked_in = function
          | [] -> Lwt.return `Declined
          | folder :: rest ->
              let* answer = allowed folder in
              (match answer with `Allowed -> Lwt.return `Allowed | `Declined -> asked_in rest)
        in
        let* approval = asked_in extra in
        (match approval with
        | `Allowed -> looked tried asked ~given
        | `Declined -> Lwt.return_ok
          (searched_to_json
             {
               searched = within;
               projects =
                 List.map
                   (fun path ->
                     { path; name = Filename.basename path; branch = (Recent.read path).branch; remote = Discovery.remote path })
                   paths;
             }
            :> Yojson.Safe.t))
    | Ok (Listing place) -> (
        let path = Projects.Scope.path place in
        match Sys.readdir path with
        | exception Sys_error _ -> Lwt.return_error (Registry.Folder.json_of_error (Registry.Folder.Missing path))
        | names ->
            let entered name =
              let full = Filename.concat path name in
              match (hidden name, try Sys.is_directory full with Sys_error _ -> false) with
              | `Hidden, _ | `Shown, false -> None
              | `Shown, true ->
                  let kind =
                    match (Sys.file_exists (Filename.concat full ".teaide"), Sys.file_exists (Filename.concat full ".git")) with
                    | true, _ -> A_project
                    | false, true -> A_repository
                    | false, false -> A_folder
                  in
                  let changed =
                    List.fold_left
                      (fun latest path -> match Unix.stat path with { Unix.st_mtime; _ } -> Float.max latest st_mtime | exception Unix.Unix_error _ -> latest)
                      0. [ full; Filename.concat full ".git/index"; Filename.concat full ".git/logs/HEAD" ]
                  in
                  Some { name; path = full; kind; branch = (Recent.read full).branch; changed }
            in
            Lwt.return_ok
              (folders_to_json
                 {
                   path;
                   folders =
                     List.filteri
                       (fun at _ -> at < 500)
                       (List.filter_map entered
                          (List.sort (fun left right -> compare (String.lowercase_ascii left) (String.lowercase_ascii right)) (Array.to_list names)));
                 }
                :> Yojson.Safe.t))
    | Ok (Preview place) -> previewed (Projects.Scope.path place)
    | Ok (Changes place) -> (
        let path = Projects.Scope.path place in
        match Sys.readdir path with
        | exception Sys_error _ -> Lwt.return_error (Registry.Folder.json_of_error (Registry.Folder.Missing path))
        | names ->
            let repositories =
              List.filteri
                (fun at _ -> at < 200)
                (List.filter_map
                   (fun name ->
                     let full = Filename.concat path name in
                     match (hidden name, Sys.file_exists (Filename.concat full ".git")) with
                     | `Shown, true -> Some full
                     | `Hidden, _ | `Shown, false -> None)
                   (List.sort String.compare (Array.to_list names)))
            in
            let rec batched = function
              | [] -> Lwt.return []
              | rest ->
                  let* counted =
                    Lwt_list.map_p
                      (fun full -> Lwt.map (Option.map (fun changes -> { path = full; changes })) (changes_in full))
                      (List.filteri (fun at _ -> at < 16) rest)
                  in
                  let+ more = batched (List.filteri (fun at _ -> at >= 16) rest) in
                  counted @ more
            in
            let+ counted = batched repositories in
            Ok (folder_changes_to_json { path; repositories = List.filter_map Fun.id counted } :> Yojson.Safe.t))
    | Ok (Run line) -> (
        let answered code output = Ok (ran_to_json { line; code; output } :> Yojson.Safe.t) in
        match scope with
        | Scratch _ -> (
            let stub = Option.value ~default:"" (Sys.getenv_opt "TEAIDE_COMMAND_STUB") in
            let file = match String.starts_with ~prefix:"file://" stub with true -> String.sub stub 7 (String.length stub - 7) | false -> stub in
            let recorded =
              match Yojson.Safe.from_file file with
              | exception (Sys_error _ | Yojson.Json_error _) -> []
              | json -> List.map row (Option.value ~default:[] (lists json).commands)
            in
            match List.find_opt (fun (recorded : row) -> recorded.line = Some line) recorded with
            | Some recorded -> Lwt.return (answered (Option.value ~default:0 recorded.code) (Option.value ~default:"" recorded.output))
            | None -> refused (make_refusal ~code:Scratch_command ~line ~fix:"a scratch run answers only the commands its TEAIDE_COMMAND_STUB file names" ()))
        | Person { home } ->
            Lwt.catch
              (fun () ->
                Children.within ~limit:(Duration.of_seconds 20.) ~cwd:home ("/bin/sh", [| "/bin/sh"; "-c"; line |]) (fun process ->
                    let* () = Lwt_io.close process#stdin in
                    let* out = Lwt_io.read process#stdout and* err = Lwt_io.read process#stderr in
                    let+ status = process#status in
                    let output = out ^ err in
                    let output = match String.length output > 65_536 with true -> String.sub output 0 65_536 | false -> output in
                    answered (match status with Unix.WEXITED code -> code | Unix.WSIGNALED _ | Unix.WSTOPPED _ -> 124) output))
              (fun failure -> refused (make_refusal ~code:Command_failed ~line ~report:(Printexc.to_string failure) ())))
    | Ok (Open place) -> open_folder (Projects.Scope.path place)
    | Ok (Clone { url; into }) -> cloned url (Projects.Scope.path into)
    | Ok (Ask _) -> only_agents Only_agents_ask "an agent's call asks the person in its chat"
    | Ok (Move _) -> only_agents Only_agents_move "an agent's call moves the chat it works for"
    | Ok (Work _) -> only_agents Only_agents_work "a chat's turn starts work on its request"
    | Ok (Worktree _) -> only_agents Only_agents_branch "an agent's call moves the chat it works for into a new worktree"
    | Ok (Unworktree _) -> only_agents Only_agents_unbranch "an agent's call removes a worktree of the project its chat is in"
    | Ok Show -> only_agents Only_agents_diff "an agent's call shows the diff of the chat it works for"
    | Ok (Pull _ | Suggest _) -> only_agents Only_agents_review "an agent's call reviews a pull request in the chat it works for"
    | Ok (Switch _) -> only_agents Only_agents_model "an agent's call puts the chat it works for on another model"
    | Ok (Plan _) -> only_agents Only_agents_plan "an agent's call shows the plan of its own turn"
    | Ok (Groom _) -> only_agents Only_agents_groom "an agent's call offers to think its chat's task through"
  in
  let here () ~given:_ =
    let checkout = Recent.read root in
    let missing (tool, used_for, found) = Option.fold ~none:(Some { tool; used_for }) ~some:(fun _ -> None) found in
    let on_path program =
      List.find_map
        (fun folder -> let path = Filename.concat folder program in if folder <> "" && Sys.file_exists path then Some path else None)
        (String.split_on_char ':' (Option.value ~default:"" (Sys.getenv_opt "PATH")))
    in
    Lwt.return_ok
      (here_to_json
         {
           kind = (match room with Launcher _ -> A_launcher | Project -> An_open_project);
           started_in =
             (match room with
             | Launcher { started_in } when started_in <> Option.value ~default:"" (Sys.getenv_opt "HOME") && (Recent.read started_in).branch <> Recent.No_repository ->
                 Some started_in
             | Launcher _ | Project -> None);
           project = id;
           path = root;
           name = checkout.name;
           machine = Unix.gethostname ();
           home = Option.value ~default:"" (Sys.getenv_opt "HOME");
           daemon = Option.is_some socket;
           repository = checkout.branch;
           model = Model_status.read ~project:root;
           environment = Model_status.environment ();
           version = Version.number;
           missing =
             List.filter_map missing
               [
                 ("git", "projects and their history", on_path "git");
                 ("claude", (match Build.current with Release -> "chats in your own Claude Code" | Development _ -> "Claude Code as the agents' model"), on_path "claude");
                 ("Chrome", "the widget maker's design review", Design.Browser.chrome ());
                 ("node", "JavaScript and TypeScript projects", on_path "node");
                 ("opam", "OCaml projects", on_path "opam");
               ];
         }
        :> Yojson.Safe.t)
  in
  let recently () ~given:_ =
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
            (fun project -> match row project with { id = Some id; state = Some state; _ } -> Some (id, state) | _ -> None)
            (Option.value ~default:[] (lists json).projects))
        listed
    in
    let* facts =
      Lwt_list.map_p
        (fun (entry : Registry.entry) ->
          let rows tool key =
            Lwt.map
              (Option.map (fun json -> Option.value ~default:[] (key (lists json))))
              (ask (Call { project = entry.id; integration = "agents"; tool; arguments = Derived.no_fields }))
          in
          let state = List.assoc_opt entry.id states in
          let* running, waiting =
            match state with
            | Some "running" ->
                let* agents = rows "agents" (fun listed -> listed.agents) and* waiting = rows "waiting" (fun listed -> listed.waiting) in
                Lwt.return
                  ( Option.map (fun agents -> List.length (List.filter (fun agent -> (row agent).state = Some "running") agents)) agents,
                    Option.map
                      (List.map (fun waiting ->
                        let waiting = row waiting and null = Derived.Foreign.Foreign `Null in
                        { kind = Option.value ~default:null waiting.waiting; title = Option.value ~default:null waiting.title }))
                      waiting )
            | Some _ | None -> Lwt.return (None, None)
          in
          Lwt.return (entry.folder.real, (entry.id, state, running, waiting)))
        registry
    in
    let known (recent : Recent.t) =
      Option.map
        (fun (id, state, running, waiting) ->
          {
            id;
            path = recent.path;
            name = recent.name;
            branch = recent.branch;
            active = (match recent.activity with Recent.Last time -> Some time | Never -> None);
            state;
            model = Model_status.read ~project:recent.path;
            running;
            waiting;
          })
        (List.assoc_opt recent.path facts)
    in
    Lwt.return_ok
      (recent_to_json
         {
           now = Unix.gettimeofday ();
           projects = List.filter_map known (Recent.order (List.map (fun (entry : Registry.entry) -> Recent.read entry.folder.real) registry));
         }
        :> Yojson.Safe.t)
  in
  let initializing () ~given:_ =
    let step name arguments next =
      Lwt.bind (run_git root arguments) (function
        | Ok () -> next ()
        | Error report -> refused (make_refusal ~code:Git_failed ~step:name ~report ()))
    in
    match (room, (Recent.read root).branch) with
    | Launcher _, _ -> refused (make_refusal ~code:No_project ())
    | Project, (On _ | Detached _) -> refused (make_refusal ~code:Already_a_repository ~path:root ())
    | Project, (Unborn _ | No_repository) ->
        step "init" [ "init" ] (fun () ->
            Result.fold
              ~error:(fun (`Local_state report | `Project_ignores report) ->
                refused (make_refusal ~code:Git_failed ~step:"ignore" ~report ()))
              ~ok:(fun () ->
                step "add" [ "add"; "-A" ] (fun () ->
                    step "commit" [ "commit"; "--allow-empty"; "-m"; "Start the repository" ] (fun () ->
                        Lwt.return_ok (initialized_to_json { repository = (Recent.read root).branch } :> Yojson.Safe.t))))
              (Result.bind (Project_ignores.write_if_missing ~project:root) (fun () -> Local_state.keep_out_of_git ~project:root)))
  in
  let suggesting () ~given:_ =
    let* grepped =
      git root
        [
          "grep"; "-n"; "-I"; "-w"; "-E"; "TODO|FIXME|HACK|XXX"; "--"; "."; ":(exclude)*.min.*"; ":(exclude)*.lock"; ":(exclude)*lock.json";
          ":(exclude)*lock.yaml"; ":(exclude)vendor/**"; ":(exclude)node_modules/**"; ":(exclude)dist/**"; ":(exclude)_build/**";
        ]
    in
    let* tests = Integration.Hub.call hub ~integration:"tests" ~tool:"tests_results" (run_of_to_json { run = "latest" } :> Yojson.Safe.t) in
    let failing =
      Result.fold
        ~error:(fun _ -> [])
        ~ok:(fun json ->
          List.filter_map
            (fun result ->
              match row result with
              | { status = Some "failed"; name = Some test; path; message; _ } -> Some (Suggestion.Failing { test; path; message = Option.value ~default:"" message })
              | _ -> None)
            (Option.value ~default:[] (lists json).results))
        tests
    in
    let markers = List.filter_map Suggestion.marker_of_grep (List.filteri (fun at _ -> at < 2000) (lines grepped)) in
    Lwt.return_ok
      (suggestions_to_json { suggestions = Suggestion.derive (failing @ markers) } :> Yojson.Safe.t)
  in
  let hosting () ~given:_ =
    let* answered = Option.fold ~none:(refused (make_refusal ~code:No_daemon ())) ~some:(fun socket -> Client.request ~socket Hosts) socket in
    let remote = Result.fold ~ok:(fun json -> Option.value ~default:[] (lists json).hosts) ~error:(fun _ -> []) answered in
    let local = { id = "local"; name = Unix.gethostname (); state = (match answered with Ok _ -> "connected" | Error _ -> "no_daemon") } in
    Lwt.return_ok (hosts_to_json { hosts = Foreign (machine_to_json local) :: remote } :> Yojson.Safe.t)
  in
  let beyond ~project ~host ~here ~tool ~integration arguments =
    let project = Derived.Words.spoken project and host = Derived.Words.spoken host in
    match (project, host) with
    | None, None -> here ()
    | Some project, None when Some project = id || project = root -> here ()
    | project, host ->
        Option.fold
          ~none:(refused (make_refusal ~code:Missing_argument ~argument:"project" ()))
          ~some:(fun project -> daemon ?host (Call { project; integration; tool; arguments }))
          project
  in
  let working ({ project; host } : of_project) ~given:_ =
    beyond ~project ~host ~here:worktrees ~integration:"node" ~tool:"worktrees" Derived.no_fields
  in
  let threading { thread; project; host } ~given:_ =
    let asked = (thread_of_to_json { thread = Derived.Words.said thread } :> Yojson.Safe.t) in
    beyond ~project ~host ~integration:"agents" ~tool:"thread" asked ~here:(fun () ->
        Lwt.map (Result.map_error (fun error -> (Integration.Hub.error_to_json error :> Yojson.Safe.t))) (Integration.Hub.call hub ~integration:"agents" ~tool:"thread" asked))
  in
  let connecting { target = asked; accept_new; remote_home } ~given:_ =
    match (Target.parse (Derived.Words.said asked), Option.map Remote_home.parse (Derived.Words.spoken remote_home)) with
    | Error (`Target error), _ -> Lwt.return_error (Target.json_of_error error)
    | Ok _, Some (Error (`Remote_home (Remote_home.Unsafe found))) -> refused (make_refusal ~code:Unsafe_remote_home ~remote_home:found ())
    | Ok target, ((None | Some (Ok _)) as home) ->
        over (Derived.Words.said asked) (daemon (Connect { target; config = None; home = Option.map Result.get_ok home; trust = Cli.trusting accept_new; jump = []; env = [] }))
  in
  Integration.Hub.host hub ~name:integration ~title:"Projects and hosts" ~category:"TeaIDE" ~changed:(fun () -> Lwt_unix.sleep 5.)
    ([
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"here"
        ~about:
          "Where this core runs: the launcher, with no project open, or a project with its id on this machine's daemon, its folder, \
           whether a daemon runs it, what its checkout is on, the model its agents use, TeaIDE's version and the tools this machine lacks."
        Reads Derived.nothing here;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"recent"
        ~about:
          "The projects this machine's daemon knows, most recently worked on first: folder, branch, when TeaIDE last wrote its log, \
           whether its core runs, its agents at work, what waits for the person, and the model it names."
        Reads Derived.nothing recently;
    ]
    @ List.map
        (Integration.Offer.served
           ~touches:Projects.Lookup.touches
           (fun asked ~given -> looked (ref []) asked ~given))
        Projects.Lookup.offers
    @ [
        Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"clone"
          ~about:
            "Clones a git repository into a new folder with the person's own git and credentials (the folder's name with -2, -3… when it is taken), then opens it as a project."
          Changes { schema = cloning_jsonschema; of_json = cloning_of_json } (fun { url; folder } ~given:_ -> cloned (Derived.Words.said url) (expand (Derived.Words.said folder)));
        Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Project) ~name:"init_repository"
          ~about:
            "Makes this project a git repository: git init, a .gitignore for dependencies, build output and secrets when the folder \
             has none, TeaIDE's own state kept out of git, and a first commit of every file git does not ignore, so agents have a \
             commit to branch from."
          Changes Derived.nothing initializing;
        Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Project) ~name:"suggestions"
          ~about:
            "Goals this project's repository suggests, at most three: a failing test of the latest run, then marker comments (FIXME, TODO, \
             HACK, XXX) in tracked files, each with where it was found."
          Reads Derived.nothing suggesting;
        Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"hosts"
          ~about:"This machine and every remote host it connects to over ssh, with each one's connection state."
          Reads Derived.nothing hosting;
        Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"projects"
          ~about:"The projects open on a machine: folder, state and address."
          Reads { schema = on_host_jsonschema; of_json = on_host_of_json } (fun ({ host } : on_host) ~given:_ -> daemon ?host:(Derived.Words.spoken host) Projects);
        Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"worktrees"
          ~about:
            "A project's worktrees: the main checkout and each goal's and agent's, with branch, changes, goal, agents and threads. Where told is too_slow, git took too long there and changes are unknown."
          Reads { schema = of_project_jsonschema; of_json = of_project_of_json } working;
        Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"thread"
          ~about:"One Ask thread with every turn, from this project or, through the daemon, from another project or host."
          Reads { schema = of_thread_jsonschema; of_json = of_thread_of_json } threading;
        Integration.Hub.typed ~touches:(fun { Projects.Lookup.folder; _ } -> Integration.Touch.Root [ Derived.Words.said folder ]) ~name:"open"
          ~about:
            "Opens a folder as a project on a machine and answers its address; on a remote host, through a local port that ssh carries."
          Changes Projects.Lookup.placing (fun { folder; host } ~given:_ -> open_folder ?host:(Derived.Words.spoken host) (Derived.Words.said folder));
        Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"close"
          ~about:"Closes a project: its core stops; its log, worktrees and files stay."
          Changes { schema = closing_jsonschema; of_json = closing_of_json } (fun { project; host } ~given:_ -> daemon ?host:(Derived.Words.spoken host) (Close { project = Derived.Words.said project }));
        Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"connect"
          ~about:
            "Connects to a host over the person's own ssh, installs or updates TeaIDE there, and starts or reuses its daemon."
          Changes { schema = connecting_jsonschema; of_json = connecting_of_json } connecting;
        Integration.Hub.typed ~touches:(fun ({ host; _ } : looking) -> Integration.Touch.Host_place (Derived.Words.said host)) ~name:"surroundings"
          ~about:"The folders inside a folder of a connected host, and whether Claude Code there is installed and signed in, and as whom."
          Reads { schema = looking_jsonschema; of_json = looking_of_json }
          (fun ({ host; under } : looking) ~given:_ ->
            over (Derived.Words.said host) (daemon ~host:(Derived.Words.said host) (Surroundings { under = Option.value ~default:"~" (Derived.Words.spoken under) })));
        Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"disconnect"
          ~about:"Drops the ssh connection to a host; its daemon and agents keep running there."
          Changes { schema = disconnecting_jsonschema; of_json = disconnecting_of_json } (fun ({ host } : disconnecting) ~given:_ -> daemon (Disconnect { host = Derived.Words.said host }));
      ])
