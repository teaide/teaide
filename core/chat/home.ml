type error = Unreadable of { path : string; report : string } | Unwritable of { path : string; report : string }

let resolve dir =
  let absolute = match Unix.realpath dir with path -> path | exception Unix.Unix_error _ -> dir in
  let read, write = Unix.pipe ~cloexec:true () in
  let quiet = Unix.openfile "/dev/null" [ Unix.O_WRONLY ] 0 in
  let answer =
    match
      Unix.create_process "git" [| "git"; "-C"; absolute; "rev-parse"; "--path-format=absolute"; "--git-common-dir" |] Unix.stdin write quiet
    with
    | exception Unix.Unix_error _ ->
        Unix.close write;
        None
    | child ->
        Unix.close write;
        let output = In_channel.input_all (Unix.in_channel_of_descr read) in
        let rec reaped () = match Unix.waitpid [] child with _, status -> status | exception Unix.Unix_error (Unix.EINTR, _, _) -> reaped () in
        (match reaped () with Unix.WEXITED 0 -> Some (String.trim output) | WEXITED _ | WSIGNALED _ | WSTOPPED _ -> None)
  in
  Unix.close quiet;
  (try Unix.close read with Unix.Unix_error _ -> ());
  Option.value ~default:absolute
    (Option.bind answer (fun common -> if Filename.basename common = ".git" then Some (Filename.dirname common) else None))

let identity ~home =
  let folder = Filename.concat home ".teaide" in
  let path = Filename.concat folder "project.json" in
  match Yojson.Safe.from_file path with
  | json -> (
      match Yojson.Safe.Util.member "id" json with
      | `String written -> Result.map_error (fun (`Ulid _) -> `Home (Unreadable { path; report = "id is not a ULID" })) (Ulid.of_string written)
      | _ -> Error (`Home (Unreadable { path; report = "no id" })))
  | exception Yojson.Json_error report -> Error (`Home (Unreadable { path; report }))
  | exception Sys_error _ -> (
      let id = Ulid.fresh ~time:(int_of_float (Unix.gettimeofday () *. 1000.)) in
      match
        (if not (Sys.file_exists folder) then Sys.mkdir folder 0o700);
        Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_excl; Open_text ] 0o600 path (fun channel ->
            Out_channel.output_string channel (Yojson.Safe.pretty_to_string (`Assoc [ ("id", `String (Ulid.to_string id)) ]) ^ "\n"))
      with
      | () -> Ok id
      | exception Sys_error report -> Error (`Home (Unwritable { path; report })))
