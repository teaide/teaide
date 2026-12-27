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

let ( let* ) = Lwt.bind
let most_files = 300
let most_text = 524_288

let git root ?input arguments =
  Lwt.map
    (function Ok { Git_program.status = Unix.WEXITED 0; out; _ } -> out | Ok _ | Error (`Git_program _) -> "")
    (Git_program.run ?input ~env:[ ("GIT_OPTIONAL_LOCKS", "0") ] ([ "-C"; root; "-c"; "core.fsmonitor=" ] @ arguments))

let listed out = List.filter (fun path -> String.length path > 0 && not (String.contains path '\n')) (String.split_on_char '\000' out)
let told = function `Text text when not (String.contains text '\000') -> text | `Text _ | `Absent | `Untold -> ""

let committed root objects =
  let* sizes = git root ~input:(String.concat "" (List.map (fun name -> name ^ "\n") objects)) [ "cat-file"; "--batch-check=%(objectsize)" ] in
  let sized = List.combine objects (List.take (List.length objects) (List.map int_of_string_opt (String.split_on_char '\n' sizes) @ List.map (fun _ -> None) objects)) in
  let* texts =
    git root ~input:(String.concat "" (List.filter_map (function name, Some size when size <= most_text -> Some (name ^ "\n") | _ -> None) sized)) [ "cat-file"; "--batch=" ]
  in
  let _, told =
    List.fold_left
      (fun (at, told) (_, size) ->
        match size with
        | Some size when size <= most_text && at + 1 + size <= String.length texts -> (at + size + 2, `Text (String.sub texts (at + 1) size) :: told)
        | Some _ -> (at, `Untold :: told)
        | None -> (at, `Absent :: told))
      (0, []) sized
  in
  Lwt.return (List.rev told)

let differing root =
  let* tracked = git root [ "diff"; "--name-only"; "--no-renames"; "--relative"; "--ignore-submodules=all"; "-z"; "HEAD"; "--"; "." ] in
  let* untracked = git root [ "ls-files"; "--others"; "--exclude-standard"; "-z" ] in
  let* prefix = git root [ "rev-parse"; "--show-prefix" ] in
  let paths = List.take most_files (List.sort_uniq String.compare (listed tracked @ listed untracked)) in
  let* before = committed root (List.map (fun path -> Printf.sprintf "HEAD:%s%s" (String.trim prefix) path) paths) in
  Lwt.return
    (List.filter_map
       (fun (file, before) ->
         let path = Filename.concat root file in
         let after =
           match Unix.lstat path with
           | exception Unix.Unix_error _ -> `Absent
           | { st_kind = Unix.S_REG; st_size; _ } when st_size <= most_text -> (
               match In_channel.with_open_bin path In_channel.input_all with text -> `Text text | exception Sys_error _ -> `Untold)
           | { st_kind = Unix.S_LNK; _ } -> ( match Unix.readlink path with text -> `Text text | exception Unix.Unix_error _ -> `Untold)
           | _ -> `Untold
         in
         let changed status : Protocol.chat_change = { diff = Diff_id "uncommitted"; file; status; before = told before; after = told after; standing = Change_uncommitted } in
         match (before, after) with
         | `Absent, `Absent -> None
         | `Absent, _ -> Some (changed Change_added)
         | _, `Absent -> Some (changed Change_deleted)
         | _ -> Some (changed Change_modified))
       (List.combine paths before))

let between root ~from ~until =
  let* named = git root [ "diff"; "--name-only"; "--no-renames"; "--ignore-submodules=all"; "-z"; from; until ] in
  let every = listed named in
  let paths = List.take most_files every in
  let* before = committed root (List.map (fun path -> from ^ ":" ^ path) paths) in
  let* after = committed root (List.map (fun path -> until ^ ":" ^ path) paths) in
  Lwt.return
    ( List.map2
        (fun file (before, after) : Protocol.chat_change ->
          {
            diff = Diff_id "pull";
            file;
            status = (match (before, after) with `Absent, _ -> Change_added | _, `Absent -> Change_deleted | _ -> Change_modified);
            before = told before;
            after = told after;
            standing = Change_pulled;
          })
        paths (List.combine before after),
      List.length every - List.length paths )

let uncommitted =
  let checkouts = Latest.create () in
  fun t ->
    let told_whole (change : Protocol.chat_change) =
      List.exists (fun (own : Protocol.chat_change) -> String.equal own.file change.file && String.equal own.before change.before) t.changes
    in
    Lwt.map (List.filter (fun change -> not (told_whole change))) (Latest.read checkouts t.root (fun () -> differing t.root))
