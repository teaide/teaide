open Jsonkit.Primitives

type error = Unwritable of { path : string; report : string }

(** A project's chats as the file keeps them. *)
type listed = { project : Protocol.chat_project; chats : Protocol.chat_row list } [@@deriving json]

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
          (Yojson.Basic.to_string (listed_to_json { project; chats = rows })));
    Sys.rename (path ^ ".part") path
  with
  | () -> Ok ()
  | exception Sys_error report -> Error (`Listing (Unwritable { path; report }))

let read ~home =
  let parsed path =
    match In_channel.with_open_bin path In_channel.input_all with
    | exception Sys_error _ -> None
    | text -> (
        match Yojson.Safe.from_string text with
        | exception Yojson.Json_error _ -> None
        | json ->
            Option.map
              (fun found ->
                let { project; chats } = Older.document ~printed:`On_a_line ~path ~was:text found in
                (project, chats))
              (Result.to_option (Older.read (Derived.read listed_of_json) ~convert:(Older.value Older.listing) json)))
  in
  match Sys.readdir (folder home) with
  | exception Sys_error _ -> []
  | names ->
      List.filter_map
        (fun name -> if Filename.check_suffix name ".json" then parsed (Filename.concat (folder home) name) else None)
        (List.sort String.compare (Array.to_list names))
