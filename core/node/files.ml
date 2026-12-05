(** How far a search went: files read, matches newest first, files too big that the glob names, why it stopped. *)
type scan = { files : int; found : Tools.found list; oversized : string list; stopped : string option }



let answered ~folder (request : Scheme.request) =
  let withheld = [ ".git"; ".teaide"; ".ssh"; ".gnupg"; ".aws"; ".netrc" ] in
  let rooted folder =
    let home = Option.value ~default:"/" (Sys.getenv_opt "HOME") in
    match (folder, Filename.is_relative folder) with
    | "~", _ -> home
    | _, _ when String.starts_with ~prefix:"~/" folder -> Filename.concat home (String.sub folder 2 (String.length folder - 2))
    | _, true -> Filename.concat home folder
    | _, false -> folder in
  let located ~folder path =
    let names = List.filter (fun name -> name <> "" && name <> ".") (String.split_on_char '/' path) in
    Option.fold
      ~none:(Ok (List.fold_left Filename.concat (rooted folder) names))
      ~some:(fun name -> Error (name ^ " is not served"))
      (List.find_opt (fun name -> name = ".." || List.mem name withheld || String.contains name '\000') names) in
  let contents file = match In_channel.with_open_bin file In_channel.input_all with text -> Some text | exception Sys_error _ -> None in
  let version text = Digest.to_hex (Digest.string text) in
  let rec made directory =
    match Sys.file_exists directory with
    | true -> ()
    | false ->
        made (Filename.dirname directory);
        (match Sys.mkdir directory 0o755 with () -> () | exception Sys_error _ -> ()) in
  let scanned ~folder ~pattern ~glob =
    let root = rooted folder in
    let skipped = [ "node_modules"; "_build"; "_opam" ] in
    let rec walk relative scan =
      match Sys.readdir (Filename.concat root relative) with
      | exception Sys_error _ -> scan
      | names ->
          List.fold_left
            (fun scan name ->
              let path = match relative with "" -> name | _ -> relative ^ "/" ^ name in
              match (scan.files >= 20_000, List.length scan.found >= 2_000, List.mem name withheld || List.mem name skipped) with
              | _, _, true -> scan
              | true, _, false -> { scan with stopped = Some "it stopped after 20,000 files; narrow the glob" }
              | false, true, false -> { scan with stopped = Some "it stopped at 2,000 matches; narrow the pattern or the glob" }
              | false, false, false -> (
                  match Unix.lstat (Filename.concat root path) with
                  | { st_kind = S_DIR; _ } -> walk path scan
                  | { st_kind = S_REG; st_size; _ } when st_size <= 1_048_576 ->
                      {
                        scan with
                        files = scan.files + 1;
                        found =
                          Option.fold ~none:scan.found
                            ~some:(fun text ->
                              match String.contains (String.sub text 0 (min 8000 (String.length text))) '\000' with
                              | true -> scan.found
                              | false -> List.rev_append (Tools.search ~pattern ~glob ~path text) scan.found)
                            (contents (Filename.concat root path));
                      }
                  | { st_kind = S_REG; _ } -> (
                      match Tools.search ~pattern:"" ~glob ~path "" with [] -> scan | _ :: _ -> { scan with oversized = path :: scan.oversized })
                  | _ -> scan
                  | exception Unix.Unix_error _ -> scan))
            scan
            (List.sort compare (Array.to_list names))
    in
    let scan = walk "" { files = 0; found = []; oversized = []; stopped = None } in
    let found = List.map (fun (found : Tools.found) -> { Scheme.path = found.path; line = found.line; text = found.text }) (List.filteri (fun at _ -> at < 2_000) (List.rev scan.found)) in
    match
      ( (match List.length scan.found > 2_000 with true -> Some "it stopped at 2,000 matches; narrow the pattern or the glob" | false -> scan.stopped),
        List.rev scan.oversized )
    with
    | None, [] -> Scheme.Found found
    | stopped, oversized ->
        Cut
          {
            found;
            why =
              String.concat "; "
                (Option.to_list stopped
                @ match oversized with [] -> [] | _ :: _ -> [ "files over 1 MiB were not searched: " ^ String.concat ", " oversized ]);
          } in
  let committed placed =
    let latest = List.fold_left (fun kept (file, text) -> List.filter (fun (other, _) -> not (String.equal other file)) kept @ [ (file, text) ]) [] placed in
    let temporary file = file ^ ".teaide-commit" and backup file = file ^ ".teaide-was" in
    let quiet undo = match undo () with () -> () | exception (Sys_error _ | Unix.Unix_error _) -> () in
    let made = ref [] and written = ref [] and swapped = ref [] in
    let rec folders directory =
      match Sys.file_exists directory with
      | true -> ()
      | false ->
          folders (Filename.dirname directory);
          Sys.mkdir directory 0o755;
          made := directory :: !made
    in
    match
      List.iter
        (fun (file, text) ->
          (match Unix.lstat file with
          | { st_kind = S_REG; _ } -> ()
          | _ -> failwith (file ^ " is not a file")
          | exception Unix.Unix_error ((ENOENT | ENOTDIR), _, _) -> ());
          Option.iter
            (fun text ->
              folders (Filename.dirname file);
              written := file :: !written;
              Out_channel.with_open_bin (temporary file) (fun channel -> Out_channel.output_string channel text))
            text)
        latest;
      List.iter
        (fun (file, text) ->
          match Sys.file_exists file with
          | true ->
              Unix.rename file (backup file);
              swapped := (file, `Kept) :: !swapped;
              Option.iter (fun _ -> Unix.rename (temporary file) file) text
          | false ->
              Option.iter
                (fun _ ->
                  Unix.rename (temporary file) file;
                  swapped := (file, `Fresh) :: !swapped)
                text)
        latest
    with
    | () ->
        List.iter (function file, `Kept -> quiet (fun () -> Sys.remove (backup file)) | _, `Fresh -> ()) !swapped;
        Scheme.Done
    | exception (Failure why | Sys_error why | Unix.Unix_error (_, _, why)) ->
        List.iter
          (function
            | file, `Kept -> quiet (fun () -> Unix.rename (backup file) file)
            | file, `Fresh -> quiet (fun () -> Sys.remove file))
          !swapped;
        List.iter (fun file -> quiet (fun () -> Sys.remove (temporary file))) !written;
        List.iter (fun directory -> quiet (fun () -> Sys.rmdir directory)) !made;
        Refused why in
  let at path served = Lwt.return (Result.fold ~ok:served ~error:(fun why -> Scheme.Refused why) (located ~folder path)) in
  match request with
  | List path ->
      at path (fun directory ->
          match Sys.readdir directory with
          | exception Sys_error _ -> Scheme.Missing path
          | names ->
              Listing
                (List.filter_map
                   (fun name ->
                     match (List.mem name withheld, Unix.lstat (Filename.concat directory name)) with
                     | true, _ -> None
                     | false, { st_kind = S_DIR; _ } -> Some { Scheme.name; kind = Folder; size = 0 }
                     | false, { st_kind = S_REG; st_size; _ } -> Some { Scheme.name; kind = File; size = st_size }
                     | false, _ -> None
                     | exception Unix.Unix_error _ -> None)
                   (List.sort compare (Array.to_list names))))
  | Read path -> at path (fun file -> Option.fold ~none:(Scheme.Missing path) ~some:(fun text -> Scheme.Contents { text; version = Some (version text) }) (contents file))
  | Stat path -> at path (fun file -> Option.fold ~none:(Scheme.Missing path) ~some:(fun text -> Scheme.Stated (version text)) (contents file))
  | Write { path; text } ->
      at path (fun file ->
          made (Filename.dirname file);
          let temporary = file ^ ".teaide-write" in
          match
            Out_channel.with_open_bin temporary (fun channel -> Out_channel.output_string channel text);
            Unix.rename temporary file
          with
          | () -> Scheme.Done
          | exception (Sys_error why | Unix.Unix_error (_, _, why)) -> Refused why)
  | Remove path -> at path (fun file -> match Sys.remove file with () -> Scheme.Done | exception Sys_error _ -> Scheme.Missing path)
  | Search { pattern; glob } -> Lwt_preemptive.detach (fun () -> scanned ~folder ~pattern ~glob) ()
  | Commit written ->
      Lwt.return
        (Result.fold ~ok:committed ~error:(fun why -> Scheme.Refused why)
           (List.fold_right
              (fun ({ path; text } : Scheme.written) placed -> Result.bind placed (fun placed -> Result.map (fun file -> (file, text) :: placed) (located ~folder path)))
              written (Ok [])))

let request_to_json (request : Scheme.request) =
  let op name fields = `Assoc (("op", `String name) :: fields) in
  match request with
  | List path -> op "list" [ ("path", `String path) ]
  | Read path -> op "read" [ ("path", `String path) ]
  | Stat path -> op "stat" [ ("path", `String path) ]
  | Remove path -> op "remove" [ ("path", `String path) ]
  | Write { path; text } -> op "write" [ ("path", `String path); ("text", `String text) ]
  | Search { pattern; glob } -> op "search" [ ("pattern", `String pattern); ("glob", `String glob) ]
  | Commit written ->
      op "commit"
        [ ("written", `List (List.map (fun ({ path; text } : Scheme.written) -> `Assoc [ ("path", `String path); ("text", Option.fold ~none:`Null ~some:(fun text -> `String text) text) ]) written)) ]

let request_of_json json =
  let open Yojson.Safe.Util in
  match
    let text key = to_string (member key json) in
    match text "op" with
    | "list" -> Scheme.List (text "path")
    | "read" -> Read (text "path")
    | "stat" -> Stat (text "path")
    | "remove" -> Remove (text "path")
    | "write" -> Write { path = text "path"; text = text "text" }
    | "search" -> Search { pattern = text "pattern"; glob = text "glob" }
    | "commit" -> Commit (List.map (fun written -> { Scheme.path = to_string (member "path" written); text = to_string_option (member "text" written) }) (to_list (member "written" json)))
    | other -> raise (Type_error ("unknown op " ^ other, json))
  with
  | request -> Ok request
  | exception Type_error (report, _) -> Error (`Files report)

let response_to_json (response : Scheme.response) =
  let matches found = `List (List.map (fun (found : Scheme.found) -> `Assoc [ ("path", `String found.path); ("line", `Int found.line); ("text", `String found.text) ]) found) in
  match response with
  | Listing entries ->
      `Assoc
        [
          ( "listing",
            `List
              (List.map
                 (fun (entry : Scheme.entry) ->
                   `Assoc [ ("name", `String entry.name); ("kind", `String (match entry.kind with File -> "file" | Folder -> "folder")); ("size", `Int entry.size) ])
                 entries) );
        ]
  | Contents { text; version } -> `Assoc [ ("contents", `Assoc [ ("text", `String text); ("version", Option.fold ~none:`Null ~some:(fun version -> `String version) version) ]) ]
  | Done -> `Assoc [ ("done", `Null) ]
  | Found found -> `Assoc [ ("found", matches found) ]
  | Cut { found; why } -> `Assoc [ ("cut", `Assoc [ ("found", matches found); ("why", `String why) ]) ]
  | Stated version -> `Assoc [ ("stated", `String version) ]
  | Missing path -> `Assoc [ ("missing", `String path) ]
  | Refused why -> `Assoc [ ("refused", `String why) ]
  | Unsupported -> `Assoc [ ("unsupported", `Null) ]
  | Unavailable why -> `Assoc [ ("unavailable", `String why) ]

let response_of_json json =
  let open Yojson.Safe.Util in
  let matches = List.map (fun found -> { Scheme.path = to_string (member "path" found); line = to_int (member "line" found); text = to_string (member "text" found) }) in
  match
    match json with
    | `Assoc [ ("listing", `List entries) ] ->
        Scheme.Listing
          (List.map
             (fun entry ->
               {
                 Scheme.name = to_string (member "name" entry);
                 kind = (match to_string (member "kind" entry) with "folder" -> Folder | _ -> File);
                 size = to_int (member "size" entry);
               })
             entries)
    | `Assoc [ ("contents", contents) ] -> Contents { text = to_string (member "text" contents); version = to_string_option (member "version" contents) }
    | `Assoc [ ("done", _) ] -> Done
    | `Assoc [ ("found", `List found) ] -> Found (matches found)
    | `Assoc [ ("cut", cut) ] -> Cut { found = matches (to_list (member "found" cut)); why = to_string (member "why" cut) }
    | `Assoc [ ("stated", `String version) ] -> Stated version
    | `Assoc [ ("missing", `String path) ] -> Missing path
    | `Assoc [ ("refused", `String why) ] -> Refused why
    | `Assoc [ ("unsupported", _) ] -> Unsupported
    | `Assoc [ ("unavailable", `String why) ] -> Unavailable why
    | other -> raise (Type_error ("not a scheme answer", other))
  with
  | response -> Ok response
  | exception Type_error (report, _) -> Error (`Files report)
