(** Why a workspace call failed. *)
type error =
  | Outside of string  (** Empty, absolute, or climbing out with [..]. *)
  | Root of string  (** The project root itself. *)
  | Git_folder of string  (** Inside [.git]. *)
  | Paths_not_strings  (** [paths] holds something other than strings. *)
  | Paths_not_list  (** [paths] is neither a list nor lines of text. *)
  | Unreadable of { path : string; report : string }  (** The system's report. *)
  | Unwritable of { path : string; report : string }  (** The system's report. *)
  | Untrashable of { path : string; report : string }  (** The system's report. *)
  | Conflict of { path : string; version : string }  (** The file changed since the edit began; its current version. *)
  | Vanished of string  (** The file to overwrite is gone. *)
  | Exists of string
  | Uncreatable of { path : string; report : string }  (** The system's report. *)
  | Not_directory of string
  | Unrenamable of { path : string; report : string }  (** The system's report. *)
  | Edits_malformed of int  (** The edit at this index lacks a number or the new text. *)

let skipped = [ ".git"; "_build"; "node_modules"; ".teaide"; "_opam"; "dist" ]

let failure = function
  | `Tool (failure : Tool.failure) -> failure
  | `Search error -> Files_search.failure error
  | `Files error ->
      let reported path report = `Assoc [ ("path", `String path); ("report", `String report) ] in
      let code, id, text =
        match error with
        | Outside path -> ("outside_project", `String path, "Path is outside the project: " ^ path)
        | Root path -> ("project_root", `String path, "Path points at the project root: " ^ path)
        | Git_folder path -> ("git_folder", `String path, "The .git folder cannot be changed: " ^ path)
        | Paths_not_strings -> ("paths_not_strings", `Null, "paths must hold strings")
        | Paths_not_list -> ("paths_not_list", `Null, "paths must be a list of paths")
        | Unreadable { path; report } -> ("unreadable", reported path report, "Cannot read " ^ path ^ ": " ^ report)
        | Unwritable { path; report } -> ("unwritable", reported path report, "Cannot write " ^ path ^ ": " ^ report)
        | Untrashable { path; report } ->
            ("untrashable", reported path report, "Cannot move " ^ path ^ " to the trash: " ^ report)
        | Conflict { path; version } ->
            ( "version_conflict",
              `Assoc [ ("path", `String path); ("version", `String version) ],
              "Conflict: " ^ path ^ " changed after the edit began (current version " ^ version ^ ")" )
        | Vanished path -> ("vanished", `String path, "Conflict: " ^ path ^ " no longer exists")
        | Exists path -> ("exists", `String path, "Already exists: " ^ path)
        | Uncreatable { path; report } -> ("uncreatable", reported path report, "Cannot create " ^ path ^ ": " ^ report)
        | Not_directory path -> ("not_directory", `String path, "This is a file, not a folder: " ^ path)
        | Unrenamable { path; report } -> ("unrenamable", reported path report, "Cannot rename " ^ path ^ ": " ^ report)
        | Edits_malformed index -> ("edits_malformed", `Int index, Printf.sprintf "Edit %d needs line, column, endLine, endColumn and newText" index)
      in
      { Tool.code; id; text }

let inside path =
  if path = "" || not (Filename.is_relative path) || List.mem ".." (String.split_on_char '/' path) then Error (`Files (Outside path))
  else Ok path

let editable path =
  Result.bind (inside path) (fun path ->
      match List.filter (fun part -> part <> "" && part <> ".") (String.split_on_char '/' path) with
      | [] -> Error (`Files (Root path))
      | parts when List.mem ".git" parts -> Error (`Files (Git_folder path))
      | parts -> Ok (String.concat "/" parts))

let paths arguments =
  let given =
    match Yojson.Safe.Util.member "paths" arguments with
    | `Null -> Ok []
    | `String text -> Ok (List.filter (fun path -> path <> "") (List.map String.trim (String.split_on_char '\n' text)))
    | `List items ->
        List.fold_right
          (fun item rest ->
            Result.bind rest (fun rest ->
                Option.to_result ~none:(`Files Paths_not_strings)
                  (Option.map (fun path -> path :: rest) (Yojson.Safe.Util.to_string_option item))))
          items (Ok [])
    | _ -> Error (`Files Paths_not_list)
  in
  Result.bind given (fun given ->
      List.fold_right (fun path rest -> Result.bind rest (fun rest -> Result.map (fun path -> path :: rest) (editable path))) given (Ok []))

let sha256 text =
  let mask = 0xFFFFFFFF in
  let rotate x n = ((x lsr n) lor (x lsl (32 - n))) land mask in
  let rounds =
    [|
      0x428a2f98; 0x71374491; 0xb5c0fbcf; 0xe9b5dba5; 0x3956c25b; 0x59f111f1; 0x923f82a4; 0xab1c5ed5; 0xd807aa98; 0x12835b01; 0x243185be;
      0x550c7dc3; 0x72be5d74; 0x80deb1fe; 0x9bdc06a7; 0xc19bf174; 0xe49b69c1; 0xefbe4786; 0x0fc19dc6; 0x240ca1cc; 0x2de92c6f; 0x4a7484aa;
      0x5cb0a9dc; 0x76f988da; 0x983e5152; 0xa831c66d; 0xb00327c8; 0xbf597fc7; 0xc6e00bf3; 0xd5a79147; 0x06ca6351; 0x14292967; 0x27b70a85;
      0x2e1b2138; 0x4d2c6dfc; 0x53380d13; 0x650a7354; 0x766a0abb; 0x81c2c92e; 0x92722c85; 0xa2bfe8a1; 0xa81a664b; 0xc24b8b70; 0xc76c51a3;
      0xd192e819; 0xd6990624; 0xf40e3585; 0x106aa070; 0x19a4c116; 0x1e376c08; 0x2748774c; 0x34b0bcb5; 0x391c0cb3; 0x4ed8aa4a; 0x5b9cca4f;
      0x682e6ff3; 0x748f82ee; 0x78a5636f; 0x84c87814; 0x8cc70208; 0x90befffa; 0xa4506ceb; 0xbef9a3f7; 0xc67178f2;
    |]
  in
  let length = String.length text in
  let padded = Bytes.make ((((length + 8) / 64) + 1) * 64) '\000' in
  Bytes.blit_string text 0 padded 0 length;
  Bytes.set padded length '\x80';
  Bytes.set_int64_be padded (Bytes.length padded - 8) (Int64.of_int (length * 8));
  let state = [| 0x6a09e667; 0xbb67ae85; 0x3c6ef372; 0xa54ff53a; 0x510e527f; 0x9b05688c; 0x1f83d9ab; 0x5be0cd19 |] in
  let words = Array.make 64 0 in
  for block = 0 to (Bytes.length padded / 64) - 1 do
    for i = 0 to 15 do
      words.(i) <- Int32.to_int (Bytes.get_int32_be padded ((block * 64) + (i * 4))) land mask
    done;
    for i = 16 to 63 do
      let low = words.(i - 15) and high = words.(i - 2) in
      let s0 = rotate low 7 lxor rotate low 18 lxor (low lsr 3) and s1 = rotate high 17 lxor rotate high 19 lxor (high lsr 10) in
      words.(i) <- (words.(i - 16) + s0 + words.(i - 7) + s1) land mask
    done;
    let v = Array.copy state in
    for i = 0 to 63 do
      let e = v.(4) and a = v.(0) in
      let t1 =
        (v.(7) + (rotate e 6 lxor rotate e 11 lxor rotate e 25) + ((e land v.(5)) lxor (lnot e land mask land v.(6))) + rounds.(i) + words.(i))
        land mask
      in
      let t2 = ((rotate a 2 lxor rotate a 13 lxor rotate a 22) + ((a land v.(1)) lxor (a land v.(2)) lxor (v.(1) land v.(2)))) land mask in
      v.(7) <- v.(6);
      v.(6) <- v.(5);
      v.(5) <- v.(4);
      v.(4) <- (v.(3) + t1) land mask;
      v.(3) <- v.(2);
      v.(2) <- v.(1);
      v.(1) <- v.(0);
      v.(0) <- (t1 + t2) land mask
    done;
    Array.iteri (fun i value -> state.(i) <- (state.(i) + value) land mask) v
  done;
  String.concat "" (Array.to_list (Array.map (Printf.sprintf "%08x") state))

let rec ensure_directory root relative =
  let full = Filename.concat root relative in
  if relative <> "." && relative <> "" && not (Sys.file_exists full) then (
    ensure_directory root (Filename.dirname relative);
    Unix.mkdir full 0o755)

let trash root path =
  let now = Unix.gettimeofday () in
  let t = Unix.localtime now in
  let stamp =
    Printf.sprintf "%04d%02d%02d-%02d%02d%02d-%03d" (t.tm_year + 1900) (t.tm_mon + 1) t.tm_mday t.tm_hour t.tm_min t.tm_sec
      (int_of_float (Float.rem now 1. *. 1000.))
  in
  let rec free attempt =
    let folder = if attempt = 0 then stamp else Printf.sprintf "%s-%d" stamp attempt in
    let target = String.concat "/" [ ".teaide"; "trash"; folder; path ] in
    match Unix.lstat (Filename.concat root target) with
    | exception Unix.Unix_error (Unix.ENOENT, _, _) -> target
    | _ -> free (attempt + 1)
  in
  match
    ignore (Unix.lstat (Filename.concat root path));
    let target = free 0 in
    ensure_directory root (Filename.dirname target);
    Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_trunc ] 0o644 (Filename.concat root ".teaide/trash/.gitignore") (fun channel ->
        Out_channel.output_string channel "*\n");
    Unix.rename (Filename.concat root path) (Filename.concat root target);
    target
  with
  | exception Sys_error report -> Error (`Files (Untrashable { path; report }))
  | exception Unix.Unix_error (error, _, _) -> Error (`Files (Untrashable { path; report = Unix.error_message error }))
  | target -> Ok target

let walk root =
  let rec go relative depth acc =
    let full = if relative = "" then root else Filename.concat root relative in
    match Sys.readdir full with
    | exception Sys_error _ -> acc
    | names ->
        Array.sort compare names;
        Array.fold_left
          (fun acc name ->
            if List.mem name skipped || String.length name = 0 || (name.[0] = '.' && name <> ".gitignore") then acc
            else
              let path = if relative = "" then name else Filename.concat relative name in
              if Sys.is_directory (Filename.concat root path) then go path (depth + 1) ((path, `Directory, depth) :: acc)
              else (path, `File, depth) :: acc)
          acc names
  in
  List.rev (go "" 0 [])

let language path =
  match Filename.extension path with
  | ".ml" | ".mli" -> "ocaml"
  | ".elm" -> "elm"
  | ".js" | ".mjs" -> "javascript"
  | ".ts" -> "typescript"
  | ".md" -> "markdown"
  | ".json" -> "json"
  | ".css" | ".scss" -> "css"
  | ".html" -> "html"
  | ".py" -> "python"
  | ".sh" -> "shell"
  | _ -> "text"

let located root path =
  let rec resolve candidate rest =
    match Unix.realpath candidate with
    | real -> Some (List.fold_left Filename.concat real rest)
    | exception Unix.Unix_error _ -> (
        match Unix.lstat candidate with
        | _ -> None
        | exception Unix.Unix_error _ ->
            if Filename.dirname candidate = candidate then None else resolve (Filename.dirname candidate) (Filename.basename candidate :: rest))
  in
  let real_root = match Unix.realpath root with real -> real | exception Unix.Unix_error _ -> root in
  let standing relative =
    match String.split_on_char '/' (String.lowercase_ascii relative) with
    | ".git" :: _ -> `Private
    | ".teaide" :: ("agents.json" | "integrations.json" | "toolchain.json" | "model.json" | "brief.md") :: [] -> `Shared
    | ".teaide" :: ("rules" | "threads" | "workspace") :: _ :: _ -> `Shared
    | ".teaide" :: _ -> `Private
    | _ -> `Shared
  in
  match resolve (Filename.concat root path) [] with
  | Some real when real = real_root -> Ok path
  | Some real when String.starts_with ~prefix:(real_root ^ "/") real && not (String.contains path '\000') -> (
      match standing (String.sub real (String.length real_root + 1) (String.length real - String.length real_root - 1)) with
      | `Shared -> Ok path
      | `Private -> Error (`Files (Outside path)))
  | Some _ | None -> Error (`Files (Outside path))

let tools root =
  let inside path = Result.bind (inside path) (located root) in
  let editable path = Result.bind (editable path) (located root) in
  let paths arguments =
    Result.bind (paths arguments) (fun given ->
        List.fold_right (fun path rest -> Result.bind rest (fun rest -> Result.map (fun path -> path :: rest) (located root path))) given (Ok []))
  in
  let read path = In_channel.with_open_bin (Filename.concat root path) In_channel.input_all in
  let files () = List.filter_map (fun (path, kind, _) -> if kind = `File then Some path else None) (walk root) in
  let current path = match read path with exception Sys_error _ -> None | text -> Some text in
  let write path text =
    let full = Filename.concat root path in
    let temporary = Filename.concat (Filename.dirname full) (Printf.sprintf ".%s.teaide-%d" (Filename.basename full) (Unix.getpid ())) in
    match
      (let channel = Unix.out_channel_of_descr (Unix.openfile temporary [ O_WRONLY; O_CREAT; O_EXCL; O_CLOEXEC ] 0o600) in
       Fun.protect ~finally:(fun () -> close_out channel) (fun () -> Out_channel.output_string channel text));
      Option.iter (Unix.chmod temporary) (match Unix.stat full with exception Unix.Unix_error _ -> None | stat -> Some stat.st_perm);
      Unix.rename temporary full
    with
    | exception Sys_error report -> Error (`Files (Unwritable { path; report }))
    | exception Unix.Unix_error (error, _, _) ->
        (try Sys.remove temporary with Sys_error _ -> ());
        Error (`Files (Unwritable { path; report = Unix.error_message error }))
    | () -> Ok (sha256 text)
  in
  let needed_path arguments key = Result.bind (Tool.argument arguments key) editable in
  let candidates () =
    let listed =
      match
        Unix.open_process_args_full "git"
          [| "git"; "-C"; root; "ls-files"; "-z"; "--cached"; "--others"; "--exclude-standard" |]
          (Unix.environment ())
      with
      | exception Unix.Unix_error _ -> None
      | (output, entry, errors) as process -> (
          close_out entry;
          let text = In_channel.input_all output in
          ignore (In_channel.input_all errors);
          match Unix.close_process_full process with
          | Unix.WEXITED 0 -> Some (List.filter (fun path -> path <> "") (String.split_on_char '\000' text))
          | _ -> None)
    in
    Option.fold ~none:(files ())
      ~some:(fun listed ->
        List.sort_uniq compare
          (List.filter (fun path -> not (List.exists (fun part -> List.mem part skipped) (String.split_on_char '/' path))) listed))
      listed
  in
  let searchable path =
    Option.bind (match Unix.stat (Filename.concat root path) with exception Unix.Unix_error _ -> None | stat -> Some stat) (fun stat ->
        if stat.Unix.st_kind <> Unix.S_REG || stat.st_size > 4_000_000 then None
        else Option.bind (current path) (fun text -> if String.contains text '\000' then None else Some text))
  in
  let within scope path = scope = [] || List.exists (fun prefix -> path = prefix || String.starts_with ~prefix:(prefix ^ "/") path) scope in
  let paged arguments shape =
    Result.bind (Files_search.parse arguments) (fun query ->
        Result.map
          (fun scope ->
            let listed = Files_search.scope query (List.filter (within scope) (candidates ())) in
            let limit = max 1 (Tool.number arguments "limit" ~default:500) in
            let cursor = max 0 (Tool.number arguments "cursor" ~default:0) in
            let started = Unix.gettimeofday () in
            let rec go index found count = function
              | [] -> (List.rev found, count, `Null)
              | _ when count >= limit -> (List.rev found, count, `Int index)
              | _ when Unix.gettimeofday () -. started > (if count > 0 then 0.04 else 0.3) -> (List.rev found, count, `Int index)
              | path :: rest -> (
                  match Option.map (fun text -> (text, Files_search.hits query text)) (searchable path) with
                  | None | Some (_, []) -> go (index + 1) found count rest
                  | Some (text, hits) -> go (index + 1) (shape query path text hits :: found) (count + List.length hits) rest)
            in
            let found, count, next = go cursor [] 0 (List.filteri (fun index _ -> index >= cursor) listed) in
            `Assoc
              [
                ("files", `List found);
                ("count", `Int count);
                ("searched", `Int (match next with `Int stopped -> stopped | _ -> List.length listed));
                ("total", `Int (List.length listed));
                ("next", next);
              ])
          (paths arguments))
  in
  let matched query path hits extra =
    `Assoc
      ([
         ("path", `String path);
         ("count", `Int (List.length hits));
         ( "matches",
           `List
             (List.filteri (fun index _ -> index < 200)
                (List.mapi (fun index hit -> `Assoc (Files_search.found_json index hit @ extra query hit)) hits)) );
       ])
  in
  let search_fields =
    [
      Tool.optional "regex" `Boolean "Read the pattern as a regular expression (Perl syntax without lookaround or backreferences)";
      Tool.optional "ignoreCase" `Boolean "Match letters in either case";
      Tool.optional "wholeWord" `Boolean "Match only where the text stands between non-word characters";
      Tool.optional "include" `String "Globs of files to search, comma-separated (src/**, *.ts); a glob without / matches at any depth";
      Tool.optional "exclude" `String "Globs of files to skip, comma-separated";
    ]
  in
  let page_fields =
    [
      Tool.optional "cursor" `Integer "Where to go on: the previous answer's next; 0 by default";
      Tool.optional "limit" `Integer "Matches in one answer, 500 by default; the answer ends at a file's end";
    ]
  in
  let scope_field =
    Tool.optional "paths" `String "Files or folders to search: a JSON array of strings or one path per line; the whole project by default"
  in
  [
    {
      Tool.name = "directory_tree";
      about = "Every file and folder of the project in order, with its depth.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ("root", `String root);
                 ( "entries",
                   `List
                     (List.map
                        (fun (path, kind, depth) ->
                          `Assoc
                            [
                              ("path", `String path);
                              ("name", `String (Filename.basename path));
                              ("kind", `String (match kind with `File -> "file" | `Directory -> "directory"));
                              ("depth", `Int depth);
                            ])
                        (walk root)) );
               ]));
    };
    {
      name = "read_file";
      about = "The text of a project file.";
      access = Tool.Reads;
      fields = [ Tool.required "path" `String "Path from the project root" ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (Result.bind (Tool.argument arguments "path") inside) (fun path ->
                 match read path with
                 | exception Sys_error report -> Error (`Files (Unreadable { path; report }))
                 | text ->
                     Ok (`Assoc [ ("path", `String path); ("language", `String (language path)); ("text", `String text) ]))));
    };
    {
      name = "search_files";
      about = "Files whose name holds the letters of the query in order.";
      access = Tool.Reads;
      fields = [ Tool.required "query" `String "Letters of the name" ];
      run =
        (fun arguments ->
          let query = String.lowercase_ascii (Option.value ~default:"" (Tool.text arguments "query")) in
          let matches path =
            let path = String.lowercase_ascii path in
            let rec go i j = i = String.length query || (j < String.length path && go (if query.[i] = path.[j] then i + 1 else i) (j + 1)) in
            go 0 0
          in
          Ok (`Assoc [ ("paths", `List (List.filteri (fun i _ -> i < 50) (List.filter matches (files ())) |> List.map (fun p -> `String p))) ]));
    };
    {
      name = "grep";
      about =
        "Matches of a text or regular expression in project files that git does not ignore, grouped by file, a page at a time: each match has its line, column, the text before it, the match and the text after it.";
      access = Tool.Reads;
      fields = (Tool.required "pattern" `String "Text to look for, on one line" :: search_fields) @ page_fields;
      run = (fun arguments -> Result.map_error failure (paged arguments (fun query path _ hits -> matched query path hits (fun _ _ -> []))));
    };
    {
      name = "write_file";
      about = "Write the whole text of a project file; base is the sha256 of the text the edit started from, so that nobody else's edits are overwritten.";
      access = Tool.Changes;
      fields =
        [
          Tool.required "path" `String "Path from the project root";
          Tool.required "text" `String "The new text of the file";
          Tool.optional "base" `String "sha256 (hex) of the text the edit started from";
        ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (needed_path arguments "path") (fun path ->
                 Result.bind (Tool.argument arguments "text") (fun text ->
                     let saved () = Result.map (fun version -> `Assoc [ ("path", `String path); ("version", `String version) ]) (write path text) in
                     match (Tool.text arguments "base", Option.map sha256 (current path)) with
                     | None, _ -> saved ()
                     | Some base, Some version when version = base -> saved ()
                     | Some _, Some version -> Error (`Files (Conflict { path; version }))
                     | Some _, None -> Error (`Files (Vanished path))))));
    };
    {
      name = "edit_file";
      about =
        "Replace ranges of a project file: each edit has line, column, endLine and endColumn (from 1, columns in characters, the end excluded) and newText; base is the sha256 of the text the edits were made against.";
      access = Tool.Changes;
      fields =
        [
          Tool.required "path" `String "Path from the project root";
          Tool.required "edits" `Objects "[{line, column, endLine, endColumn, newText}]";
          Tool.optional "base" `String "sha256 (hex) of the text the edits were made against";
        ];
      run =
        (fun arguments ->
          let ranges =
            let open Yojson.Safe.Util in
            let edits = match member "edits" arguments with `List edits -> edits | _ -> [] in
            List.fold_right
              (fun (index, edit) rest ->
                Result.bind rest (fun rest ->
                    let number key = to_int_option (member key edit) in
                    match (number "line", number "column", number "endLine", number "endColumn", to_string_option (member "newText" edit)) with
                    | Some line, Some column, Some end_line, Some end_column, Some text ->
                        Ok (({ Lsp_text.line; column }, { Lsp_text.line = end_line; column = end_column }, text) :: rest)
                    | _ -> Error (`Files (Edits_malformed index))))
              (List.mapi (fun index edit -> (index, edit)) edits)
              (Ok [])
          in
          Result.map_error failure
            (Result.bind (needed_path arguments "path") (fun path ->
                 Result.bind ranges (fun ranges ->
                     match (current path, Tool.text arguments "base") with
                     | None, _ -> Error (`Files (Vanished path))
                     | Some text, Some base when sha256 text <> base -> Error (`Files (Conflict { path; version = sha256 text }))
                     | Some text, (Some _ | None) ->
                         Result.map
                           (fun version -> `Assoc [ ("path", `String path); ("version", `String version); ("edits", `Int (List.length ranges)) ])
                           (write path (Lsp_text.replaced (Lsp_text.of_string text) ranges))))));
    };
    {
      name = "create_file";
      about = "Create a new file; an existing one is left untouched.";
      access = Tool.Changes;
      fields = [ Tool.required "path" `String "Path from the project root"; Tool.optional "text" `String "Initial text, empty by default" ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (needed_path arguments "path") (fun path ->
                 let text = Option.value ~default:"" (Tool.text arguments "text") in
                 match
                   ensure_directory root (Filename.dirname path);
                   Unix.openfile (Filename.concat root path) [ Unix.O_WRONLY; Unix.O_CREAT; Unix.O_EXCL; Unix.O_CLOEXEC ] 0o644
                 with
                 | exception Unix.Unix_error (Unix.EEXIST, _, _) -> Error (`Files (Exists path))
                 | exception Unix.Unix_error (error, _, _) -> Error (`Files (Uncreatable { path; report = Unix.error_message error }))
                 | descriptor ->
                     let channel = Unix.out_channel_of_descr descriptor in
                     Out_channel.output_string channel text;
                     Out_channel.close channel;
                     Ok (`Assoc [ ("path", `String path); ("version", `String (sha256 text)) ]))));
    };
    {
      name = "create_directory";
      about = "Create a folder together with any missing parents.";
      access = Tool.Changes;
      fields = [ Tool.required "path" `String "Path from the project root" ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (needed_path arguments "path") (fun path ->
                 match ensure_directory root path with
                 | exception Unix.Unix_error (error, _, _) -> Error (`Files (Uncreatable { path; report = Unix.error_message error }))
                 | () when Sys.is_directory (Filename.concat root path) -> Ok (`Assoc [ ("path", `String path) ])
                 | () -> Error (`Files (Not_directory path)))));
    };
    {
      name = "rename_path";
      about = "Rename or move a file or folder within the project.";
      access = Tool.Changes;
      fields = [ Tool.required "from" `String "What to rename"; Tool.required "to" `String "The new path" ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (needed_path arguments "from") (fun source ->
                 Result.bind (needed_path arguments "to") (fun target ->
                     match Unix.lstat (Filename.concat root target) with
                     | _ -> Error (`Files (Exists target))
                     | exception Unix.Unix_error (Unix.ENOENT, _, _) -> (
                         match
                           ensure_directory root (Filename.dirname target);
                           Unix.rename (Filename.concat root source) (Filename.concat root target)
                         with
                         | exception Unix.Unix_error (error, _, _) ->
                             Error (`Files (Unrenamable { path = source; report = Unix.error_message error }))
                         | () -> Ok (`Assoc [ ("from", `String source); ("to", `String target) ]))
                     | exception Unix.Unix_error (error, _, _) ->
                         Error (`Files (Unreadable { path = target; report = Unix.error_message error }))))));
    };
    {
      name = "delete_path";
      about = "Move a file or folder to the trash in .teaide/trash (nothing is deleted for good).";
      access = Tool.Changes;
      fields = [ Tool.required "path" `String "Path from the project root" ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (needed_path arguments "path") (fun path ->
                 Result.map (fun target -> `Assoc [ ("path", `String path); ("trash", `String target) ]) (trash root path))));
    };
    {
      name = "find_replace";
      about =
        "Show what replacing a text or regular expression in project files would change, without changing anything: the matches grouped by file with each one's replacement, and each file's version for apply_replace.";
      access = Tool.Reads;
      fields =
        (Tool.required "pattern" `String "Text to look for, on one line"
        :: Tool.required "replacement" `String "What to put instead; with regex, $1 to $9 and $& are the groups and the whole match"
        :: scope_field :: search_fields)
        @ page_fields;
      run =
        (fun arguments ->
          Result.map_error failure
            (paged arguments (fun query path text hits ->
                 match matched query path hits (fun query hit -> [ ("replacement", `String (Files_search.replaced query hit)) ]) with
                 | `Assoc fields -> `Assoc (fields @ [ ("version", `String (sha256 text)) ])
                 | other -> other)));
    };
    {
      name = "apply_replace";
      about =
        "Replace a text or regular expression in project files: in every file the query covers, or only in the files of only, each limited to some matches by their index from find_replace and refused when its version changed.";
      access = Tool.Changes;
      fields =
        (Tool.required "pattern" `String "Text to look for, on one line"
        :: Tool.required "replacement" `String "What to put instead; with regex, $1 to $9 and $& are the groups and the whole match"
        :: scope_field :: search_fields)
        @ [
            Tool.optional "only" `Objects
              "[{path, version?, keep?: [index], skip?: [index]}]: the files to change, at the version find_replace gave, keeping or skipping matches by index";
          ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (Files_search.parse arguments) (fun query ->
                 Result.bind (paths arguments) (fun scope ->
                     Result.bind (Files_search.reach arguments) (fun reach ->
                         let targets =
                           match reach with
                           | Files_search.Everywhere ->
                               Ok
                                 (List.map
                                    (fun path -> { Files_search.path; version = None; selection = Every })
                                    (Files_search.scope query (List.filter (within scope) (candidates ()))))
                           | Listed targets ->
                               List.fold_right
                                 (fun (target : Files_search.target) rest ->
                                   Result.bind rest (fun rest -> Result.map (fun path -> { target with path } :: rest) (editable target.path)))
                                 targets (Ok [])
                         in
                         let planned =
                           Result.bind targets (fun targets ->
                               List.fold_right
                                 (fun (target : Files_search.target) rest ->
                                   Result.bind rest (fun rest ->
                                       match (searchable target.path, target.version, reach) with
                                       | None, _, Files_search.Everywhere -> Ok rest
                                       | None, _, Listed _ -> Error (`Files (Vanished target.path))
                                       | Some text, Some version, _ when sha256 text <> version ->
                                           Error (`Files (Conflict { path = target.path; version = sha256 text }))
                                       | Some text, (Some _ | None), _ -> (
                                           match Files_search.rewritten query target.selection text with
                                           | _, 0 -> Ok rest
                                           | after, count -> Ok ((target.path, after, count) :: rest))))
                                 targets (Ok []))
                         in
                         Result.bind planned (fun planned ->
                             Result.map
                               (fun changed ->
                                 `Assoc
                                   [
                                     ( "files",
                                       `List
                                         (List.map
                                            (fun (path, count, version) ->
                                              `Assoc [ ("path", `String path); ("count", `Int count); ("version", `String version) ])
                                            changed) );
                                     ("count", `Int (List.fold_left (fun total (_, count, _) -> total + count) 0 changed));
                                   ])
                               (List.fold_right
                                  (fun (path, after, count) rest ->
                                    Result.bind rest (fun rest -> Result.map (fun version -> (path, count, version) :: rest) (write path after)))
                                  planned (Ok []))))))));
    };
    {
      name = "file_info";
      about = "Size, line count, language, modification time and version (sha256) of a file.";
      access = Tool.Reads;
      fields = [ Tool.required "path" `String "Path from the project root" ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (Result.bind (Tool.argument arguments "path") inside) (fun path ->
                 match (Unix.stat (Filename.concat root path), read path) with
                 | exception Unix.Unix_error (error, _, _) -> Error (`Files (Unreadable { path; report = Unix.error_message error }))
                 | exception Sys_error report -> Error (`Files (Unreadable { path; report }))
                 | stat, text ->
                     let t = Unix.gmtime stat.st_mtime in
                     let breaks = List.length (String.split_on_char '\n' text) - 1 in
                     Ok
                       (`Assoc
                          [
                            ("path", `String path);
                            ("size", `Int stat.st_size);
                            ("lines", `Int (if text = "" || String.ends_with ~suffix:"\n" text then breaks else breaks + 1));
                            ("language", `String (language path));
                            ( "modified",
                              `String
                                (Printf.sprintf "%04d-%02d-%02dT%02d:%02d:%02dZ" (t.tm_year + 1900) (t.tm_mon + 1) t.tm_mday t.tm_hour t.tm_min t.tm_sec) );
                            ("version", `String (sha256 text));
                          ]))));
    };
  ]

let answers =
  let versioned = Answer.(Fields [ required "path" Text; required "version" Text ]) in
  let page matches =
    Answer.(
      Fields
        [
          required "files" (Many (Fields ([ required "path" Text; required "count" Whole; required "matches" (Many (Fields matches)) ])));
          required "count" Whole;
          required "searched" Whole;
          required "total" Whole;
          required "next" (Maybe Whole);
        ])
  in
  let hit = Answer.[ required "index" Whole; required "line" Whole; required "column" Whole; required "before" Text; required "text" Text; required "after" Text ] in
  Answer.
    [
      ( "directory_tree",
        Fields
          [
            required "root" Text;
            required "entries"
              (Many (Fields [ required "path" Text; required "name" Text; required "kind" (Choice [ "file"; "directory" ]); required "depth" Whole ]));
          ] );
      ("read_file", Fields [ required "path" Text; required "language" Text; required "text" Text ]);
      ("search_files", Fields [ required "paths" (Many Text) ]);
      ("grep", page hit);
      ("write_file", versioned);
      ("edit_file", Fields [ required "path" Text; required "version" Text; required "edits" Whole ]);
      ("create_file", versioned);
      ("create_directory", Fields [ required "path" Text ]);
      ("rename_path", Fields [ required "from" Text; required "to" Text ]);
      ("delete_path", Fields [ required "path" Text; required "trash" Text ]);
      ( "apply_replace",
        Fields [ required "files" (Many (Fields [ required "path" Text; required "count" Whole; required "version" Text ])); required "count" Whole ] );
      ( "file_info",
        Fields
          [
            required "path" Text;
            required "size" Whole;
            required "lines" Whole;
            required "language" Text;
            required "modified" Text;
            required "version" Text;
          ] );
    ]
