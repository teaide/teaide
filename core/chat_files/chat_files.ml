type t = { workspace : Workspace.t; root : string; changes : Protocol.chat_change list }
type error = Gone of string

let opened folder changes =
  match Unix.realpath folder with
  | exception Unix.Unix_error _ -> Error (`Chat_files (Gone folder))
  | root -> (
      match (Unix.stat root).st_kind with
      | Unix.S_DIR ->
          Ok
            {
              workspace = Workspace.at root;
              root;
              changes = List.filter (fun (change : Protocol.chat_change) -> change.standing <> Protocol.Change_discarded) changes;
            }
      | _ -> Error (`Chat_files (Gone folder))
      | exception Unix.Unix_error _ -> Error (`Chat_files (Gone folder)))

let root t = t.root

let tree t =
  let cap = 20_000 in
  let added =
    List.filter_map
      (fun (change : Protocol.chat_change) -> match change.status with Change_added -> Some change.file | Change_modified | Change_deleted -> None)
      t.changes
  in
  let files = List.sort_uniq compare (List.map (String.split_on_char '/') (Code.Files.listed t.root @ added)) in
  let _, entries =
    List.fold_left
      (fun (folders, entries) parts ->
        let rec shared depth before after =
          match (before, after) with first :: before, second :: after when first = second -> shared (depth + 1) before after | _ -> depth
        in
        let within = List.filteri (fun index _ -> index < List.length parts - 1) parts in
        let kept = shared 0 folders within in
        let opened =
          List.mapi
            (fun index name : Protocol.chat_tree_entry ->
              let depth = kept + index in
              { path = String.concat "/" (List.filteri (fun at _ -> at <= depth) within); name; depth; kind = Tree_folder })
            (List.filteri (fun index _ -> index >= kept) within)
        in
        ( within,
          ({ path = String.concat "/" parts; name = List.nth parts (List.length within); depth = List.length within; kind = Tree_file }
            : Protocol.chat_tree_entry)
          :: List.rev_append opened entries ))
      ([], [])
      (List.filteri (fun index _ -> index < cap) files)
  in
  ({ entries = List.rev entries; more = max 0 (List.length files - cap) } : Protocol.chat_tree)

let read t text =
  match Workspace.Path.parse t.workspace text with
  | Error (`Path Workspace.Path.Outside) -> Error (Protocol.Path_outside { path = text })
  | Error (`Path Workspace.Path.Missing) -> Error (Protocol.File_missing { path = text })
  | Ok path -> (
      match Workspace.read path with
      | Workspace.Text { text; _ } -> Ok ({ path = Workspace.Path.relative path; text } : Protocol.chat_file)
      | Workspace.Binary -> Error (Protocol.File_binary { path = Workspace.Path.relative path })
      | Workspace.Too_large size -> Error (Protocol.File_too_large { path = Workspace.Path.relative path; size }))

let staged t =
  List.map
    (fun (change : Protocol.chat_change) ->
      match change.status with
      | Change_deleted -> Code.Search.Deleted change.file
      | Change_added | Change_modified -> Code.Search.Written { path = change.file; text = change.after })
    t.changes
