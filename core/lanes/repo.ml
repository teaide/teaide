type error = Not_a_repository of string | Git_failed of { arguments : string list; code : int; output : string } | Git_missing of Git_program.error
type room = { top : string; branch : string }
type lane = { folder : string; branch : string }
type signature = { author : string; email : string; agent : string; summary : string; trailers : (string * string) list; signing : signing }
and signing = Unsigned
type committed = Committed of string | Unchanged
type definition = { name : string; author : string }
type change = { path : string; added : int; removed : int }
type touched = { files : string list; definitions : string list }
type merged = Merged of { head : string; definitions : definition list; rebased : lane list } | Conflicted of string list | Current

let report = function
  | Not_a_repository path -> "not a git repository: " ^ path
  | Git_failed { arguments; code; output } -> Printf.sprintf "git %s exited %d: %s" (String.concat " " arguments) code output
  | Git_missing missing -> Git_program.explained missing

let git ?env ?input ~cwd arguments =
  Lwt.map
    (function
      | Error (`Git_program missing) -> Error (`Lanes (Git_missing missing))
      | Ok { Git_program.status; out; err } -> (
          match Exit_status.of_unix status with
          | Exited code -> Ok (code, out, String.trim (out ^ err))
          | Signalled _ as ended -> Ok (Exit_status.code ended, "", err)))
    (Git_program.run ?env ?input ~cwd arguments)

let ok ?env ?input ~cwd arguments =
  Lwt_result.bind (git ?env ?input ~cwd arguments) (function
    | 0, out, _ -> Lwt.return_ok (String.trim out)
    | code, _, output -> Lwt.return_error (`Lanes (Git_failed { arguments; code; output })))

let signed (signature : signature) =
  match signature.signing with
  | Unsigned ->
      [
        ("GIT_AUTHOR_NAME", signature.author);
        ("GIT_AUTHOR_EMAIL", signature.email);
        ("GIT_COMMITTER_NAME", signature.author);
        ("GIT_COMMITTER_EMAIL", signature.email);
      ]

let message (signature : signature) =
  signature.summary ^ "\n\n"
  ^ String.concat "\n" (List.map (fun (key, value) -> key ^ ": " ^ value) (("TeaIDE-Agent", signature.agent) :: signature.trailers))
  ^ "\n"

let top_of project =
  Lwt_result.bind (git ~cwd:project [ "rev-parse"; "--show-toplevel" ]) (function
    | 0, out, _ -> Lwt.return_ok (String.trim out)
    | _ -> Lwt.return_error (`Lanes (Not_a_repository project)))

let opened ~project ~wanted =
  let open Lwt_result.Syntax in
  let* top = top_of project in
  let* branches = ok ~cwd:top [ "for-each-ref"; "--format=%(refname:lstrip=2)"; "refs/heads" ] in
  let branch = Free_name.free ~taken:(String.split_on_char '\n' branches) wanted in
  Lwt_result.map (fun _ -> { top; branch }) (ok ~cwd:top [ "branch"; "--no-track"; branch; "HEAD" ])

let room ~project ~branch =
  let open Lwt_result.Syntax in
  let* top = top_of project in
  let* () =
    Lwt_result.bind (git ~cwd:top [ "rev-parse"; "--verify"; "--quiet"; "refs/heads/" ^ branch ]) (function
      | 0, _, _ -> Lwt.return_ok ()
      | _ -> Lwt_result.map ignore (ok ~cwd:top [ "branch"; branch; "HEAD" ]))
  in
  Lwt.return_ok { top; branch }

let branch (room : room) = room.branch
let head (room : room) = ok ~cwd:room.top [ "rev-parse"; "refs/heads/" ^ room.branch ]

let lane (room : room) ~name =
  let open Lwt_result.Syntax in
  let slug = String.map (function '/' -> '-' | c -> c) room.branch in
  let folder = List.fold_left Filename.concat room.top [ ".teaide"; "worktrees"; "lane-" ^ slug ^ "-" ^ name ] and branch = "teaide/lane/" ^ room.branch ^ "/" ^ name in
  match Sys.file_exists (Filename.concat folder ".git") with
  | true -> Lwt.return_ok { folder; branch }
  | false ->
      let* _ = ok ~cwd:room.top [ "worktree"; "prune" ] in
      let* () =
        Lwt_result.bind (git ~cwd:room.top [ "rev-parse"; "--verify"; "--quiet"; "refs/heads/" ^ branch ]) (function
          | 0, _, _ -> Lwt_result.map ignore (ok ~cwd:room.top [ "worktree"; "add"; "-q"; folder; branch ])
          | _ -> Lwt_result.map ignore (ok ~cwd:room.top [ "worktree"; "add"; "-q"; "-b"; branch; folder; "refs/heads/" ^ room.branch ]))
      in
      Lwt.return_ok { folder; branch }

let folder (lane : lane) = lane.folder
let lane_branch (lane : lane) = lane.branch

let committed (lane : lane) signature =
  let open Lwt_result.Syntax in
  let* _ = ok ~cwd:lane.folder [ "add"; "-A" ] in
  Lwt_result.bind (git ~cwd:lane.folder [ "diff"; "--cached"; "--quiet" ]) (function
    | 0, _, _ -> Lwt.return_ok Unchanged
    | _ ->
        let* _ = ok ~env:(signed signature) ~cwd:lane.folder [ "commit"; "-q"; "-m"; message signature ] in
        Lwt_result.map (fun commit -> Committed commit) (ok ~cwd:lane.folder [ "rev-parse"; "HEAD" ]))

let changes (lane : lane) =
  let open Lwt_result.Syntax in
  let* _ = ok ~cwd:lane.folder [ "add"; "-A" ] in
  let* listed = ok ~cwd:lane.folder [ "diff"; "--cached"; "--numstat" ] in
  Lwt.return_ok
    (List.filter_map
       (fun line ->
         match String.split_on_char '\t' line with
         | [ added; removed; path ] -> Some { path; added = Option.value ~default:0 (int_of_string_opt added); removed = Option.value ~default:0 (int_of_string_opt removed) }
         | _ -> None)
       (String.split_on_char '\n' listed))

let touched (lane : lane) commit =
  let open Lwt_result.Syntax in
  let* listed = ok ~cwd:lane.folder [ "diff"; "--name-only"; commit ^ "^"; commit ] in
  let files = List.filter (( <> ) "") (String.split_on_char '\n' listed) in
  let shown rev path = Lwt.map (function Ok (0, out, _) -> out | Ok _ | Error _ -> "") (git ~cwd:lane.folder [ "show"; rev ^ ":" ^ path ]) in
  let* definitions =
    Lwt.map Result.ok
      (Lwt_list.map_s
         (fun path ->
           Option.fold ~none:(Lwt.return [])
             ~some:(fun language ->
               Lwt.map
                 (fun (before, after) -> Definitions.changed ~before:(Definitions.of_text language before) ~after:(Definitions.of_text language after))
                 (Lwt.both (shown (commit ^ "^") path) (shown commit path)))
             (Definitions.language path))
         files)
  in
  Lwt.return_ok { files; definitions = List.sort_uniq String.compare (List.filter (( <> ) "") (List.concat definitions)) }

let caught_up (room : room) (lane : lane) =
  let open Lwt_result.Syntax in
  let* head = head room in
  Lwt_result.bind (git ~cwd:room.top [ "merge-base"; "--is-ancestor"; head; lane.branch ]) (function
    | 0, _, _ -> Lwt.return_ok `Stayed
    | _ ->
        Lwt_result.bind (git ~cwd:lane.folder [ "status"; "--porcelain" ]) (function
          | 0, "", _ -> Lwt_result.map (function 0, _, _ -> `Moved head | _ -> `Stayed) (git ~cwd:lane.folder [ "merge"; "--ff-only"; "-q"; head ])
          | _ -> Lwt.return_ok `Stayed))

let merged (room : room) (lane : lane) ~others (signature : signature) =
  let open Lwt_result.Syntax in
  let cwd = room.top in
  let* old = head room in
  let* theirs = ok ~cwd [ "rev-parse"; "refs/heads/" ^ lane.branch ] in
  Lwt_result.bind (git ~cwd [ "merge-base"; "--is-ancestor"; theirs; old ]) (function
    | 0, _, _ -> Lwt.return_ok Current
    | _ -> (
        let* written =
          Lwt_result.bind (git ~cwd [ "merge-tree"; "--write-tree"; "--name-only"; "--no-messages"; old; theirs ]) (function
            | (0 | 1), out, _ -> Lwt.return_ok (List.filter (( <> ) "") (String.split_on_char '\n' out))
            | code, _, output -> Lwt.return_error (`Lanes (Git_failed { arguments = [ "merge-tree" ]; code; output })))
        in
        match written with
        | [] -> Lwt.return_error (`Lanes (Git_failed { arguments = [ "merge-tree" ]; code = 0; output = "no tree" }))
        | tree :: conflicted -> (
            let conflicted = List.sort_uniq String.compare conflicted in
            let* base = ok ~cwd [ "merge-base"; old; theirs ] in
            let shown rev path = Lwt.map (function Ok (0, out, _) -> Some out | Ok _ | Error _ -> None) (git ~cwd [ "show"; rev ^ ":" ^ path ]) in
            let* changed_here = ok ~cwd [ "diff"; "--name-only"; base; old ] in
            let* changed_there = ok ~cwd [ "diff"; "--name-only"; base; theirs ] in
            let both =
              List.filter
                (fun path -> path <> "" && List.mem path (String.split_on_char '\n' changed_there) && not (List.mem path conflicted))
                (String.split_on_char '\n' changed_here)
            in
            let kept unresolved path = function `Textual -> unresolved @ [ path ] | `Clean -> unresolved in
            let rec settle resolved unresolved definitions = function
              | [] -> Lwt.return_ok (resolved, unresolved, definitions)
              | (path, met) :: rest -> (
                  Lwt.bind (Lwt.all [ shown base path; shown old path; shown theirs path ]) @@ fun sides ->
                  match (Definitions.language path, sides) with
                  | Some language, [ Some base; Some ours; Some mine ] -> (
                      match Definitions.merged language ~base ~ours ~theirs:mine with
                      | Conflicted _ -> settle resolved (kept unresolved path met) definitions rest
                      | Merged { text; ours; theirs = brought } ->
                          let* blob = ok ~cwd ~input:text [ "hash-object"; "-w"; "--stdin" ] in
                          let* listed = ok ~cwd [ "ls-tree"; theirs; "--"; path ] in
                          let mode = Option.value ~default:"100644" (List.nth_opt (String.split_on_char ' ' listed) 0) in
                          Lwt_result.bind (git ~cwd [ "log"; "-1"; "--no-merges"; "--format=%(trailers:key=TeaIDE-Agent,valueonly)"; old; "--"; path ]) @@ fun (code, out, _) ->
                          let by = match (code, String.trim out) with 0, author when author <> "" -> author | _ -> "the room" in
                          settle
                            (resolved @ [ (path, mode, blob) ])
                            unresolved
                            (definitions @ List.map (fun name -> { name; author = by }) ours @ List.map (fun name -> { name; author = signature.agent }) brought)
                            rest)
                  | (Some _ | None), _ -> settle resolved (kept unresolved path met) definitions rest)
            in
            let* settled = settle [] [] [] (List.map (fun path -> (path, `Textual)) conflicted @ List.map (fun path -> (path, `Clean)) both) in
            match settled with
            | _, (_ :: _ as unresolved), _ -> Lwt.return_ok (Conflicted unresolved)
            | resolved, [], definitions -> (
                let* tree =
                  match resolved with
                  | [] -> Lwt.return_ok tree
                  | _ :: _ ->
                      let index = Filename.temp_file "teaide-room" ".index" in
                      Sys.remove index;
                      let env = [ ("GIT_INDEX_FILE", index) ] in
                      Lwt.finalize
                        (fun () ->
                          let* _ = ok ~env ~cwd [ "read-tree"; tree ] in
                          let* () =
                            Lwt_list.fold_left_s
                              (fun done_ (path, mode, blob) ->
                                match done_ with
                                | Error _ -> Lwt.return done_
                                | Ok () -> Lwt_result.map ignore (ok ~env ~cwd [ "update-index"; "--cacheinfo"; mode ^ "," ^ blob ^ "," ^ path ]))
                              (Ok ()) resolved
                          in
                          ok ~env ~cwd [ "write-tree" ])
                        (fun () -> Lwt.return (try Sys.remove index with Sys_error _ -> ()))
                in
                let* commit = ok ~env:(signed signature) ~cwd [ "commit-tree"; tree; "-p"; old; "-p"; theirs; "-m"; message signature ] in
                let* listed = ok ~cwd [ "worktree"; "list"; "--porcelain" ] in
                let checked_out =
                  List.fold_left
                    (fun (found, at) line ->
                      match (String.index_opt line ' ', found) with
                      | Some space, None when String.sub line 0 space = "worktree" -> (None, Some (String.sub line (space + 1) (String.length line - space - 1)))
                      | Some _, None when line = "branch refs/heads/" ^ room.branch -> (at, at)
                      | (Some _ | None), (Some _ | None) -> (found, at))
                    (None, None) (String.split_on_char '\n' listed)
                  |> fst
                in
                let* () =
                  Option.fold ~none:(Lwt.return_ok ())
                    ~some:(fun shown -> Lwt_result.map ignore (ok ~cwd:shown [ "read-tree"; "-m"; "-u"; old; commit ]))
                    checked_out
                in
                let* () =
                  Lwt.bind (ok ~cwd [ "update-ref"; "refs/heads/" ^ room.branch; commit; old ]) (function
                    | Ok _ -> Lwt.return_ok ()
                    | Error _ as refused ->
                        Lwt.map (fun _ -> refused)
                          (Option.fold ~none:Lwt.return_unit ~some:(fun shown -> Lwt.map ignore (git ~cwd:shown [ "read-tree"; "-m"; "-u"; commit; old ])) checked_out))
                in
                let* _ = ok ~cwd:lane.folder [ "merge"; "--ff-only"; "-q"; commit ] in
                let* rebased =
                  Lwt.map Result.ok @@ Lwt_list.filter_map_s
                    (fun (other : lane) ->
                      let open Lwt.Syntax in
                      let* status = git ~cwd:other.folder [ "status"; "--porcelain" ] in
                      let* before = git ~cwd:other.folder [ "rev-parse"; "HEAD" ] in
                      match status with
                      | Ok (0, "", _) ->
                          let* moved = git ~cwd:other.folder [ "merge"; "--ff-only"; "-q"; commit ] in
                          let* after = git ~cwd:other.folder [ "rev-parse"; "HEAD" ] in
                          Lwt.return (match moved with Ok (0, _, _) when after <> before -> Some other | Ok _ | Error _ -> None)
                      | Ok _ | Error _ -> Lwt.return_none)
                    others
                in
                Lwt.return_ok (Merged { head = commit; definitions; rebased })))))

let shown (room : room) commit =
  let open Lwt_result.Syntax in
  let short = String.sub commit 0 (min 7 (String.length commit)) in
  let asked arguments printed = Lwt_result.map (fun out -> ("$ git " ^ printed) :: List.filter (( <> ) "") (String.split_on_char '\n' out)) (ok ~cwd:room.top arguments) in
  let* log = asked [ "log"; "--oneline"; "-2"; room.branch ] ("log --oneline -2 " ^ room.branch) in
  let* trailers = asked [ "log"; "-1"; "--format=%an%n%(trailers)"; commit ] ("log -1 --format='%an%n%(trailers)' " ^ short) in
  Lwt.return_ok (log @ trailers)
