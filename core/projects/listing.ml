type error = Unwritable of { path : string; report : string }

let folder home = List.fold_left Filename.concat home [ "chats"; "projects" ]

let write ~home (project : Protocol.chat_project) rows =
  let path = Filename.concat (folder home) (Digest.to_hex (Digest.string project.key) ^ ".json") in
  let rec made dir =
    if not (Sys.file_exists dir) then (
      made (Filename.dirname dir);
      try Sys.mkdir dir 0o700 with Sys_error _ when Sys.file_exists dir -> ())
  in
  match
    made (Filename.dirname path);
    Out_channel.with_open_bin (path ^ ".part") (fun channel ->
        Out_channel.output_string channel
          (Yojson.Safe.to_string (`Assoc [ ("project", Protocol.chat_project_to_json project); ("chats", `List (List.map Protocol.chat_row_to_json rows)) ])));
    Sys.rename (path ^ ".part") path
  with
  | () -> Ok ()
  | exception Sys_error report -> Error (`Listing (Unwritable { path; report }))

let read ~home =
  let parsed path =
    match Yojson.Safe.from_file path with
    | exception (Sys_error _ | Yojson.Json_error _) -> None
    | json -> (
        let open Yojson.Safe.Util in
        let rows =
          match member "chats" json with
          | `List rows -> List.fold_right (fun row kept -> Option.bind kept (fun kept -> Option.map (fun row -> row :: kept) (Result.to_option (Protocol.chat_row_of_json row)))) rows (Some [])
          | _ -> None
        in
        match (Result.to_option (Protocol.chat_project_of_json (member "project" json)), rows) with
        | Some project, Some rows -> Some (project, rows)
        | None, _ | _, None -> None)
  in
  match Sys.readdir (folder home) with
  | exception Sys_error _ -> []
  | names ->
      List.filter_map
        (fun name -> if Filename.check_suffix name ".json" then parsed (Filename.concat (folder home) name) else None)
        (List.sort String.compare (Array.to_list names))
