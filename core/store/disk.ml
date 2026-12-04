let rec folder path =
  match Sys.file_exists path with
  | true -> ()
  | false -> (
      folder (Filename.dirname path);
      try Unix.mkdir path 0o755 with Unix.Unix_error (Unix.EEXIST, _, _) -> ())

let replaced path text =
  folder (Filename.dirname path);
  let fresh = path ^ ".new" in
  Out_channel.with_open_bin fresh (fun channel -> output_string channel text);
  Sys.rename fresh path

let read path = match In_channel.with_open_bin path In_channel.input_all with text -> Some text | exception Sys_error _ -> None

let rec removed path =
  match Unix.lstat path with
  | { st_kind = S_DIR; _ } ->
      Array.iter (fun name -> removed (Filename.concat path name)) (Sys.readdir path);
      Unix.rmdir path
  | _ -> Sys.remove path
  | exception Unix.Unix_error (Unix.ENOENT, _, _) -> ()

let rec size path =
  match Unix.lstat path with
  | { st_kind = S_DIR; _ } -> Array.fold_left (fun total name -> total + size (Filename.concat path name)) 0 (Sys.readdir path)
  | { st_kind = S_REG; st_size; _ } -> st_size
  | _ -> 0
  | exception Unix.Unix_error _ -> 0
