type t = { directory : string; branch : string }
type error = Not_a_repository of string | Git_failed of { arguments : string list; code : int; output : string } | Git_missing of Git_program.error
type merged = Merged of string | Conflicted of string list

let git ~cwd arguments =
  let arguments = [ "-c"; "user.name=TeaIDE agent"; "-c"; "user.email=agents@teaide.invalid" ] @ arguments in
  Lwt.map
    (function
      | Error (`Git_program missing) -> Error (`Worktree (Git_missing missing))
      | Ok { Git_program.status; out; err } -> (
          match Exit_status.of_unix status with
          | Exited code -> Ok (code, String.trim out, String.trim (out ^ err))
          | Signalled _ as ended -> Ok (Exit_status.code ended, "", err)))
    (Git_program.run ~cwd arguments)

let succeeded ~cwd arguments =
  Lwt_result.bind (git ~cwd arguments) (function
    | 0, out, _ -> Lwt.return_ok out
    | code, _, output -> Lwt.return_error (`Worktree (Git_failed { arguments; code; output })))

let exclusive =
  let lock = Lwt_mutex.create () in
  fun ~cwd arguments -> Lwt_mutex.with_lock lock (fun () -> succeeded ~cwd arguments)

let ignored ~common =
  let exclude = List.fold_left Filename.concat common [ "info"; "exclude" ] in
  let listed = match In_channel.with_open_bin exclude In_channel.input_all with text -> text | exception Sys_error _ -> "" in
  let ours = [ "/.teaide/*"; "!/.teaide/threads/"; "!/.teaide/workspace/" ] in
  let others =
    List.filter
      (fun line -> not (List.mem (String.trim line) ([ ".teaide/"; ".teaide"; "/.teaide/"; "/.teaide"; ".teaide/*" ] @ ours)))
      (String.split_on_char '\n' listed)
  in
  let wanted = String.concat "\n" (List.filter (fun line -> line <> "") others @ ours) ^ "\n" in
  if wanted <> listed then
    match
      if not (Sys.file_exists (Filename.dirname exclude)) then Sys.mkdir (Filename.dirname exclude) 0o755;
      Out_channel.with_open_bin exclude (fun channel -> Out_channel.output_string channel wanted)
    with
    | () -> ()
    | exception Sys_error _ -> ()

let excluded ~project =
  Lwt.map (Result.iter (fun common -> ignored ~common)) (succeeded ~cwd:project [ "rev-parse"; "--path-format=absolute"; "--git-common-dir" ])

type base = Head | At of string

let opened ~project ~base ~name =
  let open Lwt_result.Syntax in
  let* top =
    Lwt_result.bind (git ~cwd:project [ "rev-parse"; "--show-toplevel" ]) (function
      | 0, out, _ -> Lwt.return_ok out
      | _ -> Lwt.return_error (`Worktree (Not_a_repository project)))
  in
  let* common = succeeded ~cwd:top [ "rev-parse"; "--path-format=absolute"; "--git-common-dir" ] in
  ignored ~common;
  let directory = List.fold_left Filename.concat top [ ".teaide"; "worktrees"; name ] and branch = "teaide/" ^ name in
  let+ _ = exclusive ~cwd:top [ "worktree"; "add"; "-b"; branch; directory; (match base with Head -> "HEAD" | At name -> name) ] in
  { directory; branch }

let branched t ~name =
  let directory = Filename.concat (Filename.dirname t.directory) name and branch = "teaide/" ^ name in
  Lwt_result.map (fun _ -> { directory; branch }) (exclusive ~cwd:t.directory [ "worktree"; "add"; "-b"; branch; directory; t.branch ])

let reopened ~project ~name =
  let open Lwt_result.Syntax in
  let* top =
    Lwt_result.bind (git ~cwd:project [ "rev-parse"; "--show-toplevel" ]) (function
      | 0, out, _ -> Lwt.return_ok out
      | _ -> Lwt.return_error (`Worktree (Not_a_repository project)))
  in
  let directory = List.fold_left Filename.concat top [ ".teaide"; "worktrees"; name ] and branch = "teaide/" ^ name in
  match Sys.file_exists (Filename.concat directory ".git") with
  | true -> Lwt.return_ok { directory; branch }
  | false ->
      let* _ = exclusive ~cwd:top [ "worktree"; "prune" ] in
      let+ _ = exclusive ~cwd:top [ "worktree"; "add"; directory; branch ] in
      { directory; branch }

let directory t = t.directory

let removed t =
  let open Lwt_result.Syntax in
  let top = Filename.dirname (Filename.dirname (Filename.dirname t.directory)) in
  let* _ = exclusive ~cwd:top [ "worktree"; "remove"; t.directory ] in
  let+ _ = exclusive ~cwd:top [ "branch"; "-d"; t.branch ] in
  ()
let branch t = t.branch

let committed t ~message =
  let open Lwt_result.Syntax in
  let* _ = succeeded ~cwd:t.directory [ "add"; "-A" ] in
  Lwt_result.bind (git ~cwd:t.directory [ "diff"; "--cached"; "--quiet" ]) (function
    | 0, _, _ -> Lwt.return_ok ()
    | _ -> Lwt_result.map ignore (succeeded ~cwd:t.directory [ "commit"; "-q"; "-m"; message ]))

let unmerged directory =
  Lwt_result.map
    (fun listed -> List.filter (fun path -> path <> "") (String.split_on_char '\000' listed))
    (succeeded ~cwd:directory [ "diff"; "--name-only"; "-z"; "--diff-filter=U" ])

let merged ~into t =
  let open Lwt_result.Syntax in
  Lwt_result.bind (git ~cwd:into.directory [ "merge"; "--no-ff"; "--no-edit"; t.branch ]) (function
    | 0, _, _ -> Lwt_result.map (fun commit -> Merged commit) (succeeded ~cwd:into.directory [ "rev-parse"; "HEAD" ])
    | code, _, output -> (
        let* files = unmerged into.directory in
        match files with
        | [] -> Lwt.return_error (`Worktree (Git_failed { arguments = [ "merge"; t.branch ]; code; output }))
        | files ->
            let+ _ = succeeded ~cwd:into.directory [ "merge"; "--abort" ] in
            Conflicted files))

let resolved ~into t (side : Protocol.side) =
  let open Lwt_result.Syntax in
  let favoured, kept = match side with Theirs -> ("theirs", t.branch) | Ours -> ("ours", "HEAD") in
  let* () =
    Lwt_result.bind (git ~cwd:into.directory [ "merge"; "--no-ff"; "--no-edit"; "-X"; favoured; t.branch ]) (function
      | 0, _, _ -> Lwt.return_ok ()
      | _ ->
          let* files = unmerged into.directory in
          let* () =
            List.fold_left
              (fun settled path ->
                let* () = settled in
                Lwt_result.bind (git ~cwd:into.directory [ "cat-file"; "-e"; kept ^ ":" ^ path ]) (function
                  | 0, _, _ -> Lwt_result.map ignore (succeeded ~cwd:into.directory [ "checkout"; kept; "--"; path ])
                  | _ -> Lwt_result.map ignore (succeeded ~cwd:into.directory [ "rm"; "-q"; "--"; path ])))
              (Lwt.return_ok ()) files
          in
          Lwt_result.map ignore (succeeded ~cwd:into.directory [ "commit"; "-q"; "--no-edit" ]))
  in
  succeeded ~cwd:into.directory [ "rev-parse"; "HEAD" ]

let rewound t ~before = Lwt_result.map ignore (succeeded ~cwd:t.directory [ "reset"; "-q"; "--hard"; before ^ "^1" ])

let report = function
  | Not_a_repository path -> "not a git repository: " ^ path
  | Git_failed { arguments; code; output } -> Printf.sprintf "git %s exited %d: %s" (String.concat " " arguments) code output
  | Git_missing missing -> Git_program.explained missing
