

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
    let rec walk relative (files, found) =
      match Sys.readdir (Filename.concat root relative) with
      | exception Sys_error _ -> (files, found)
      | names ->
          List.fold_left
            (fun (files, found) name ->
              let path = match relative with "" -> name | _ -> relative ^ "/" ^ name in
              match (files >= 20_000 || List.length found >= 2_000, List.mem name withheld || List.mem name skipped) with
              | true, _ | _, true -> (files, found)
              | false, false -> (
                  match Unix.lstat (Filename.concat root path) with
                  | { st_kind = S_DIR; _ } -> walk path (files, found)
                  | { st_kind = S_REG; st_size; _ } when st_size <= 1_048_576 ->
                      ( files + 1,
                        Option.fold ~none:found
                          ~some:(fun text ->
                            match String.contains (String.sub text 0 (min 8000 (String.length text))) '\000' with
                            | true -> found
                            | false -> List.rev_append (Tools.search ~pattern ~glob ~path text) found)
                          (contents (Filename.concat root path)) )
                  | _ -> (files, found)
                  | exception Unix.Unix_error _ -> (files, found)))
            (files, found)
            (List.sort compare (Array.to_list names))
    in
    List.filteri (fun at _ -> at < 2_000) (List.rev (snd (walk "" (0, [])))) in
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
  | Search { pattern; glob } -> Lwt_preemptive.detach (fun () -> Scheme.Found (List.map (fun (found : Tools.found) -> { Scheme.path = found.path; line = found.line; text = found.text }) (scanned ~folder ~pattern ~glob))) ()

let request_to_json (request : Scheme.request) =
  let op name fields = `Assoc (("op", `String name) :: fields) in
  match request with
  | List path -> op "list" [ ("path", `String path) ]
  | Read path -> op "read" [ ("path", `String path) ]
  | Stat path -> op "stat" [ ("path", `String path) ]
  | Remove path -> op "remove" [ ("path", `String path) ]
  | Write { path; text } -> op "write" [ ("path", `String path); ("text", `String text) ]
  | Search { pattern; glob } -> op "search" [ ("pattern", `String pattern); ("glob", `String glob) ]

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
    | other -> raise (Type_error ("unknown op " ^ other, json))
  with
  | request -> Ok request
  | exception Type_error (report, _) -> Error (`Files report)

let response_to_json (response : Scheme.response) =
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
  | Found found -> `Assoc [ ("found", `List (List.map (fun (found : Scheme.found) -> `Assoc [ ("path", `String found.path); ("line", `Int found.line); ("text", `String found.text) ]) found)) ]
  | Stated version -> `Assoc [ ("stated", `String version) ]
  | Missing path -> `Assoc [ ("missing", `String path) ]
  | Refused why -> `Assoc [ ("refused", `String why) ]
  | Unsupported -> `Assoc [ ("unsupported", `Null) ]
  | Unavailable why -> `Assoc [ ("unavailable", `String why) ]

let response_of_json json =
  let open Yojson.Safe.Util in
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
    | `Assoc [ ("found", `List found) ] ->
        Found (List.map (fun found -> { Scheme.path = to_string (member "path" found); line = to_int (member "line" found); text = to_string (member "text" found) }) found)
    | `Assoc [ ("stated", `String version) ] -> Stated version
    | `Assoc [ ("missing", `String path) ] -> Missing path
    | `Assoc [ ("refused", `String why) ] -> Refused why
    | `Assoc [ ("unsupported", _) ] -> Unsupported
    | `Assoc [ ("unavailable", `String why) ] -> Unavailable why
    | other -> raise (Type_error ("not a scheme answer", other))
  with
  | response -> Ok response
  | exception Type_error (report, _) -> Error (`Files report)
