open Jsonkit.Primitives

(** What the system said of a path. *)
type reported = { path : string; report : string } [@@deriving to_json]

(** A file at a version. *)
type versioned = { path : string; version : string } [@@deriving to_json, jsonschema]

(** Why a workspace call failed. *)
type error =
  | Outside of string  (** Empty, absolute, or climbing out with [..]. *)
  | Root of string  (** The project root itself. *)
  | Git_folder of string  (** Inside [.git]. *)
  | Unreadable of reported  (** The system's report. *)
  | Unwritable of reported  (** The system's report. *)
  | Untrashable of reported  (** The system's report. *)
  | Conflict of versioned  (** The file changed since the edit began; its current version. *)
  | Vanished of string  (** The file to overwrite is gone. *)
  | Exists of string
  | Uncreatable of reported  (** The system's report. *)
  | Not_directory of string
  | Unrenamable of reported  (** The system's report. *)

let skipped = [ ".git"; "_build"; "node_modules"; ".teaide"; "_opam"; "dist" ]

let failure = function
  | `Tool (failure : Tool.failure) -> failure
  | `Search error -> Files_search.failure error
  | `Files error ->
      let code, id, text =
        match error with
        | Outside path -> ("outside_project", Tool.Named path, "Path is outside the project: " ^ path)
        | Root path -> ("project_root", Tool.Named path, "Path points at the project root: " ^ path)
        | Git_folder path -> ("git_folder", Tool.Named path, "The .git folder cannot be changed: " ^ path)
        | Unreadable ({ path; report } as told) -> ("unreadable", Tool.Described (reported_to_json told), "Cannot read " ^ path ^ ": " ^ report)
        | Unwritable ({ path; report } as told) -> ("unwritable", Tool.Described (reported_to_json told), "Cannot write " ^ path ^ ": " ^ report)
        | Untrashable ({ path; report } as told) -> ("untrashable", Tool.Described (reported_to_json told), "Cannot move " ^ path ^ " to the trash: " ^ report)
        | Conflict ({ path; version } as now) ->
            ("version_conflict", Tool.Described (versioned_to_json now), "Conflict: " ^ path ^ " changed after the edit began (current version " ^ version ^ ")")
        | Vanished path -> ("vanished", Tool.Named path, "Conflict: " ^ path ^ " no longer exists")
        | Exists path -> ("exists", Tool.Named path, "Already exists: " ^ path)
        | Uncreatable ({ path; report } as told) -> ("uncreatable", Tool.Described (reported_to_json told), "Cannot create " ^ path ^ ": " ^ report)
        | Not_directory path -> ("not_directory", Tool.Named path, "This is a file, not a folder: " ^ path)
        | Unrenamable ({ path; report } as told) -> ("unrenamable", Tool.Described (reported_to_json told), "Cannot rename " ^ path ^ ": " ^ report)
      in
      { Tool.code; id; text }

let inside path =
  if path = "" || (not (Filename.is_relative path)) || List.mem ".." (String.split_on_char '/' path) then Error (`Files (Outside path)) else Ok path

let editable path =
  Result.bind (inside path) (fun path ->
      match List.filter (fun part -> part <> "" && part <> ".") (String.split_on_char '/' path) with
      | [] -> Error (`Files (Root path))
      | parts when List.mem ".git" parts -> Error (`Files (Git_folder path))
      | parts -> Ok (String.concat "/" parts))

let paths (Derived.Lines.Lines given) =
  List.fold_right (fun path rest -> Result.bind rest (fun rest -> Result.map (fun path -> path :: rest) (editable path))) given (Ok [])

let sha256 text =
  let mask = 0xFFFFFFFF in
  let rotate x n = (x lsr n) lor (x lsl (32 - n)) land mask in
  let rounds =
    [|
      0x428a2f98;
      0x71374491;
      0xb5c0fbcf;
      0xe9b5dba5;
      0x3956c25b;
      0x59f111f1;
      0x923f82a4;
      0xab1c5ed5;
      0xd807aa98;
      0x12835b01;
      0x243185be;
      0x550c7dc3;
      0x72be5d74;
      0x80deb1fe;
      0x9bdc06a7;
      0xc19bf174;
      0xe49b69c1;
      0xefbe4786;
      0x0fc19dc6;
      0x240ca1cc;
      0x2de92c6f;
      0x4a7484aa;
      0x5cb0a9dc;
      0x76f988da;
      0x983e5152;
      0xa831c66d;
      0xb00327c8;
      0xbf597fc7;
      0xc6e00bf3;
      0xd5a79147;
      0x06ca6351;
      0x14292967;
      0x27b70a85;
      0x2e1b2138;
      0x4d2c6dfc;
      0x53380d13;
      0x650a7354;
      0x766a0abb;
      0x81c2c92e;
      0x92722c85;
      0xa2bfe8a1;
      0xa81a664b;
      0xc24b8b70;
      0xc76c51a3;
      0xd192e819;
      0xd6990624;
      0xf40e3585;
      0x106aa070;
      0x19a4c116;
      0x1e376c08;
      0x2748774c;
      0x34b0bcb5;
      0x391c0cb3;
      0x4ed8aa4a;
      0x5b9cca4f;
      0x682e6ff3;
      0x748f82ee;
      0x78a5636f;
      0x84c87814;
      0x8cc70208;
      0x90befffa;
      0xa4506ceb;
      0xbef9a3f7;
      0xc67178f2;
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
        (v.(7) + (rotate e 6 lxor rotate e 11 lxor rotate e 25) + (e land v.(5) lxor (lnot e land mask land v.(6))) + rounds.(i) + words.(i)) land mask
      in
      let t2 = ((rotate a 2 lxor rotate a 13 lxor rotate a 22) + (a land v.(1) lxor (a land v.(2)) lxor (v.(1) land v.(2)))) land mask in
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
      (Duration.to_ms (Duration.of_seconds now) mod 1000)
  in
  let rec free attempt =
    let folder = if attempt = 0 then stamp else Printf.sprintf "%s-%d" stamp attempt in
    let target = String.concat "/" [ ".teaide"; "trash"; folder; path ] in
    match Unix.lstat (Filename.concat root target) with exception Unix.Unix_error (Unix.ENOENT, _, _) -> target | _ -> free (attempt + 1)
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

type kind = File [@name "file"] | Directory [@name "directory"] [@@deriving to_json, jsonschema] [@@compact_variants]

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
    | [ ".teaide"; ("agents.json" | "integrations.json" | "toolchain.json" | "model.json" | "brief.md") ] -> `Shared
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

(** Which folders a walk enters: every one, or the root and those the person has open, with one entry of each folder beside them. *)
type entered = Every | Open of string list

let walk ~most entered root =
  let folders = Hashtbl.create 64 and waiting = Queue.create () in
  let link path = match (Unix.lstat (Filename.concat root path)).st_kind with S_LNK -> true | _ -> false | exception Unix.Unix_error _ -> true in
  let inside folder left =
    match Sys.readdir (Option.fold ~none:root ~some:(Filename.concat root) folder) with
    | exception Sys_error _ -> []
    | names ->
        Array.sort compare names;
        List.of_seq
          (Seq.take left
             (Seq.filter_map
                (fun name ->
                  match List.mem name skipped || String.length name = 0 || (name.[0] = '.' && name <> ".gitignore") with
                  | true -> None
                  | false ->
                      Option.map
                        (fun path -> (path, match Sys.is_directory (Filename.concat root path) with true -> Directory | false | (exception Sys_error _) -> File))
                        (Result.to_option (located root (Option.fold ~none:name ~some:(fun folder -> Filename.concat folder name) folder))))
                (Array.to_seq names)))
  in
  let entry folder = match (entered, folder) with Every, _ | Open _, None -> `Entered | Open opened, Some folder -> ( match List.mem folder opened with true -> `Entered | false -> `Beside) in
  let rec gathered left =
    match (left > 0, Queue.take_opt waiting) with
    | false, _ | _, None -> ()
    | true, Some folder ->
        let entries = inside folder (match entry folder with `Beside -> 1 | `Entered -> left) in
        Hashtbl.replace folders folder entries;
        (match (entry folder, entered) with
        | `Beside, _ -> ()
        | `Entered, Open _ -> List.iter (function path, Directory -> Queue.add (Some path) waiting | _, File -> ()) entries
        | `Entered, Every -> List.iter (function path, Directory when not (link path) -> Queue.add (Some path) waiting | _, (Directory | File) -> ()) entries);
        gathered (left - List.length entries)
  in
  Queue.add None waiting;
  gathered most;
  let rec told depth found folder =
    List.fold_left (fun found (path, kind) -> told (depth + 1) ((path, kind, depth) :: found) (Some path)) found (Option.value ~default:[] (Hashtbl.find_opt folders folder))
  in
  List.rev (told 0 [] None)

(** A page of a search: what it found by file, how far it looked, and where to go on. *)
type 'matched page = { files : 'matched list; count : int; searched : int; total : int; next : int option } [@@deriving to_json, jsonschema]

type matched = { path : string; count : int; matches : Files_search.found list } [@@deriving to_json, jsonschema]

(** A match with what would stand in its place. *)
type replacing = { index : int; line : int; column : int; before : string; text : string; after : string; replacement : string } [@@deriving to_json]

type replaced = { path : string; count : int; matches : replacing list; version : string } [@@deriving to_json]
type entry = { path : string; name : string; kind : kind; depth : int } [@@deriving to_json, jsonschema]
type directory_tree = {
  opened : Derived.Lines.t option;
      [@key "open"] [@option] [@description "Only the project root and these folders, a JSON array of strings or one path per line; every folder by default"]
}
[@@deriving of_json, jsonschema]

type directory_tree_answer = { root : string; entries : entry list } [@@deriving to_json, jsonschema]
type read_file = { path : string [@description "Path from the project root"] } [@@deriving of_json, jsonschema]
type read_file_answer = { path : string; language : string; text : string } [@@deriving to_json, jsonschema]
type search_files = { query : string [@description "Letters of the name"] } [@@deriving of_json, jsonschema]
type search_files_answer = { paths : string list } [@@deriving to_json, jsonschema]

type grep = {
  pattern : string; [@description "Text to look for, on one line"]
  regex : Derived.Flag.t option; [@option] [@description "Read the pattern as a regular expression (Perl syntax without lookaround or backreferences)"]
  ignore_case : Derived.Flag.t option; [@key "ignoreCase"] [@option] [@description "Match letters in either case"]
  whole_word : Derived.Flag.t option; [@key "wholeWord"] [@option] [@description "Match only where the text stands between non-word characters"]
  include_ : string option;
      [@key "include"] [@option] [@description "Globs of files to search, comma-separated (src/**, *.ts); a glob without / matches at any depth"]
  exclude : string option; [@option] [@description "Globs of files to skip, comma-separated"]
  cursor : Derived.Number.t option; [@option] [@description "Where to go on: the previous answer's next; 0 by default"]
  limit : Derived.Number.t option; [@option] [@description "Matches in one answer, 500 by default; the answer ends at a file's end"]
}
[@@deriving of_json, jsonschema]

type write_file = {
  path : string; [@description "Path from the project root"]
  text : string; [@description "The new text of the file"]
  base : string option; [@option] [@description "sha256 (hex) of the text the edit started from"]
}
[@@deriving of_json, jsonschema]

type edit = {
  line : int; [@description "From 1"]
  column : int; [@description "From 1, in characters"]
  end_line : int; [@key "endLine"]
  end_column : int; [@key "endColumn"] [@description "The end is excluded"]
  new_text : string; [@key "newText"]
}
[@@deriving of_json, jsonschema]

type edit_file = {
  path : string; [@description "Path from the project root"]
  edits : edit list; [@description "[{line, column, endLine, endColumn, newText}]"]
  base : string option; [@option] [@description "sha256 (hex) of the text the edits were made against"]
}
[@@deriving of_json, jsonschema]

type edit_file_answer = { path : string; version : string; edits : int } [@@deriving to_json, jsonschema]

type create_file = { path : string; [@description "Path from the project root"] text : string option [@option] [@description "Initial text, empty by default"] }
[@@deriving of_json, jsonschema]

type create_directory_answer = { path : string } [@@deriving to_json, jsonschema]
type rename_path = { from : string; [@description "What to rename"] to_ : string [@key "to"] [@description "The new path"] } [@@deriving of_json, jsonschema]
type rename_path_answer = { from : string; to_ : string [@key "to"] } [@@deriving to_json, jsonschema]
type delete_path_answer = { path : string; trash : string } [@@deriving to_json, jsonschema]

type find_replace = {
  pattern : string; [@description "Text to look for, on one line"]
  replacement : string; [@description "What to put instead; with regex, $1 to $9 and $& are the groups and the whole match"]
  paths : Derived.Lines.t option;
      [@option] [@description "Files or folders to search: a JSON array of strings or one path per line; the whole project by default"]
  regex : Derived.Flag.t option; [@option] [@description "Read the pattern as a regular expression (Perl syntax without lookaround or backreferences)"]
  ignore_case : Derived.Flag.t option; [@key "ignoreCase"] [@option] [@description "Match letters in either case"]
  whole_word : Derived.Flag.t option; [@key "wholeWord"] [@option] [@description "Match only where the text stands between non-word characters"]
  include_ : string option;
      [@key "include"] [@option] [@description "Globs of files to search, comma-separated (src/**, *.ts); a glob without / matches at any depth"]
  exclude : string option; [@option] [@description "Globs of files to skip, comma-separated"]
  cursor : Derived.Number.t option; [@option] [@description "Where to go on: the previous answer's next; 0 by default"]
  limit : Derived.Number.t option; [@option] [@description "Matches in one answer, 500 by default; the answer ends at a file's end"]
}
[@@deriving of_json, jsonschema]

type apply_replace = {
  pattern : string; [@description "Text to look for, on one line"]
  replacement : string; [@description "What to put instead; with regex, $1 to $9 and $& are the groups and the whole match"]
  paths : Derived.Lines.t option;
      [@option] [@description "Files or folders to search: a JSON array of strings or one path per line; the whole project by default"]
  regex : Derived.Flag.t option; [@option] [@description "Read the pattern as a regular expression (Perl syntax without lookaround or backreferences)"]
  ignore_case : Derived.Flag.t option; [@key "ignoreCase"] [@option] [@description "Match letters in either case"]
  whole_word : Derived.Flag.t option; [@key "wholeWord"] [@option] [@description "Match only where the text stands between non-word characters"]
  include_ : string option;
      [@key "include"] [@option] [@description "Globs of files to search, comma-separated (src/**, *.ts); a glob without / matches at any depth"]
  exclude : string option; [@option] [@description "Globs of files to skip, comma-separated"]
  only : Files_search.only list option;
      [@option]
      [@description
        "[{path, version?, keep?: [index], skip?: [index]}]: the files to change, at the version find_replace gave, keeping or skipping matches by index"]
}
[@@deriving of_json, jsonschema]

type file = { path : string; count : int; version : string } [@@deriving to_json, jsonschema]
type apply_replace_answer = { files : file list; count : int } [@@deriving to_json, jsonschema]
type file_info_answer = { path : string; size : int; lines : int; language : string; modified : string; version : string } [@@deriving to_json, jsonschema]

let tools root =
  let inside path = Result.bind (inside path) (located root) in
  let editable path = Result.bind (editable path) (located root) in
  let paths given =
    Result.bind (Option.fold ~none:(Ok []) ~some:paths given) (fun given ->
        List.fold_right (fun path rest -> Result.bind rest (fun rest -> Result.map (fun path -> path :: rest) (located root path))) given (Ok []))
  in
  let read path = In_channel.with_open_bin (Filename.concat root path) In_channel.input_all in
  let files () = List.filter_map (fun (path, kind, _) -> if kind = File then Some path else None) (walk ~most:200_000 Every root) in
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
  let candidates () =
    let listed =
      match Git_program.read ~input:Empty ~errors:Quiet [ "-C"; root; "ls-files"; "-z"; "--cached"; "--others"; "--exclude-standard" ] In_channel.input_all with
      | Ok (Unix.WEXITED 0, text) -> Some (List.filter (fun path -> path <> "") (String.split_on_char '\000' text))
      | Ok _ | Error (`Git_program Git_program.Not_installed) | exception Unix.Unix_error _ -> None
    in
    Option.fold ~none:(files ())
      ~some:(fun listed ->
        List.sort_uniq compare (List.filter (fun path -> not (List.exists (fun part -> List.mem part skipped) (String.split_on_char '/' path))) listed))
      listed
  in
  let searchable path =
    Option.bind
      (Option.bind (Result.to_option (located root path)) (fun path -> match Unix.stat (Filename.concat root path) with exception Unix.Unix_error _ -> None | stat -> Some stat))
      (fun stat ->
        if stat.Unix.st_kind <> Unix.S_REG || stat.st_size > 4_000_000 then None
        else Option.bind (current path) (fun text -> if String.contains text '\000' then None else Some text))
  in
  let within scope path = scope = [] || List.exists (fun prefix -> path = prefix || String.starts_with ~prefix:(prefix ^ "/") path) scope in
  let paged ~limit ~cursor ~paths:given asked shape =
    Result.bind (Files_search.parse asked) (fun query ->
        Result.map
          (fun scope ->
            let listed = Files_search.scope query (List.filter (within scope) (candidates ())) in
            let limit = max 1 (Derived.Number.value ~default:500 limit) in
            let cursor = max 0 (Derived.Number.value ~default:0 cursor) in
            let started = Unix.gettimeofday () in
            let rec go index found count = function
              | [] -> (List.rev found, count, None)
              | _ when count >= limit -> (List.rev found, count, Some index)
              | _ when Unix.gettimeofday () -. started > if count > 0 then 0.04 else 0.3 -> (List.rev found, count, Some index)
              | path :: rest -> (
                  match Option.map (fun text -> (text, Files_search.hits query text)) (searchable path) with
                  | None | Some (_, []) -> go (index + 1) found count rest
                  | Some (text, hits) -> go (index + 1) (shape query path text hits :: found) (count + List.length hits) rest)
            in
            let found, count, next = go cursor [] 0 (List.filteri (fun index _ -> index >= cursor) listed) in
            { files = found; count; searched = Option.value ~default:(List.length listed) next; total = List.length listed; next })
          (paths given))
  in
  let first shown hits = List.filteri (fun index _ -> index < 200) (List.mapi shown hits) in
  [
    Tool.typed ~name:"directory_tree" ~answer:directory_tree_answer_jsonschema ~about:"The files and folders of the project in order, with their depth, at most 20,000, the nearest to the root first." Reads
      { schema = directory_tree_jsonschema; of_json = directory_tree_of_json } directory_tree_answer_to_json (fun { opened } ->
        Ok { root; entries = List.map (fun (path, kind, depth) -> { path; name = Filename.basename path; kind; depth }) (walk ~most:20_000 (Option.fold ~none:Every ~some:(fun (Derived.Lines.Lines folders) -> Open folders) opened) root) });
    Tool.typed ~name:"read_file" ~answer:read_file_answer_jsonschema ~about:"The text of a project file." Reads
      { schema = read_file_jsonschema; of_json = read_file_of_json } read_file_answer_to_json (fun { path = given_path } ->
        Result.map_error failure
          (Result.bind (inside given_path) (fun path ->
               match read path with
               | exception Sys_error report -> Error (`Files (Unreadable { path; report }))
               | text -> Ok { path; language = language path; text })));
    Tool.typed ~name:"search_files" ~answer:search_files_answer_jsonschema ~about:"Files whose name holds the letters of the query in order." Reads
      { schema = search_files_jsonschema; of_json = search_files_of_json } search_files_answer_to_json (fun { query = given_query } ->
        let query = String.lowercase_ascii given_query in
        let matches path =
          let path = String.lowercase_ascii path in
          let rec go i j = i = String.length query || (j < String.length path && go (if query.[i] = path.[j] then i + 1 else i) (j + 1)) in
          go 0 0
        in
        Ok { paths = List.filteri (fun i _ -> i < 50) (List.filter matches (files ())) });
    Tool.typed ~name:"grep" ~answer:(page_jsonschema matched_jsonschema)
      ~about:
        "Matches of a text or regular expression in project files that git does not ignore, grouped by file, a page at a time: each match has its line, \
         column, the text before it, the match and the text after it." Reads { schema = grep_jsonschema; of_json = grep_of_json } (page_to_json matched_to_json)
      (fun { pattern; regex; ignore_case; whole_word; include_; exclude; cursor; limit } ->
        Result.map_error failure
          (paged ~limit ~cursor ~paths:None { pattern; replacement = ""; regex; ignore_case; whole_word; include_; exclude } (fun _ path _ hits ->
               { path; count = List.length hits; matches = first Files_search.found hits })));
    Tool.typed ~name:"write_file" ~answer:versioned_jsonschema
      ~about:"Write the whole text of a project file; base is the sha256 of the text the edit started from, so that nobody else's edits are overwritten."
      Changes { schema = write_file_jsonschema; of_json = write_file_of_json } versioned_to_json (fun { path = given_path; text; base } ->
        Result.map_error failure
          (Result.bind (editable given_path) (fun path ->
               let saved () = Result.map (fun version -> { path; version }) (write path text) in
               match (base, Option.map sha256 (current path)) with
               | None, _ -> saved ()
               | Some base, Some version when version = base -> saved ()
               | Some _, Some version -> Error (`Files (Conflict { path; version }))
               | Some _, None -> Error (`Files (Vanished path)))));
    Tool.typed ~name:"edit_file" ~answer:edit_file_answer_jsonschema
      ~about:
        "Replace ranges of a project file: each edit has line, column, endLine and endColumn (from 1, columns in characters, the end excluded) and newText; \
         base is the sha256 of the text the edits were made against." Changes { schema = edit_file_jsonschema; of_json = edit_file_of_json }
      edit_file_answer_to_json (fun { path = given_path; edits; base } ->
        let ranges =
          List.map
            (fun { line; column; end_line; end_column; new_text } -> ({ Lsp_text.line; column }, { Lsp_text.line = end_line; column = end_column }, new_text))
            edits
        in
        Result.map_error failure
          (Result.bind (editable given_path) (fun path ->
               match (current path, base) with
               | None, _ -> Error (`Files (Vanished path))
               | Some text, Some base when sha256 text <> base -> Error (`Files (Conflict { path; version = sha256 text }))
               | Some text, (Some _ | None) ->
                   Result.map (fun version -> { path; version; edits = List.length ranges }) (write path (Lsp_text.replaced (Lsp_text.of_string text) ranges)))));
    Tool.typed ~name:"create_file" ~answer:versioned_jsonschema ~about:"Create a new file; an existing one is left untouched." Changes
      { schema = create_file_jsonschema; of_json = create_file_of_json } versioned_to_json (fun { path = given_path; text = given_text } ->
        Result.map_error failure
          (Result.bind (editable given_path) (fun path ->
               let text = Option.value ~default:"" given_text in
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
                   Ok { path; version = sha256 text })));
    Tool.typed ~name:"create_directory" ~answer:create_directory_answer_jsonschema ~about:"Create a folder together with any missing parents." Changes
      { schema = read_file_jsonschema; of_json = read_file_of_json } create_directory_answer_to_json (fun { path = given_path } ->
        Result.map_error failure
          (Result.bind (editable given_path) (fun path ->
               match ensure_directory root path with
               | exception Unix.Unix_error (error, _, _) -> Error (`Files (Uncreatable { path; report = Unix.error_message error }))
               | () when Sys.is_directory (Filename.concat root path) -> Ok { path }
               | () -> Error (`Files (Not_directory path)))));
    Tool.typed ~name:"rename_path" ~answer:rename_path_answer_jsonschema ~about:"Rename or move a file or folder within the project." Changes
      { schema = rename_path_jsonschema; of_json = rename_path_of_json } rename_path_answer_to_json (fun { from; to_ } ->
        Result.map_error failure
          (Result.bind (editable from) (fun source ->
               Result.bind (editable to_) (fun target ->
                   match Unix.lstat (Filename.concat root target) with
                   | _ -> Error (`Files (Exists target))
                   | exception Unix.Unix_error (Unix.ENOENT, _, _) -> (
                       match
                         ensure_directory root (Filename.dirname target);
                         Unix.rename (Filename.concat root source) (Filename.concat root target)
                       with
                       | exception Unix.Unix_error (error, _, _) -> Error (`Files (Unrenamable { path = source; report = Unix.error_message error }))
                       | () -> Ok { from = source; to_ = target })
                   | exception Unix.Unix_error (error, _, _) -> Error (`Files (Unreadable { path = target; report = Unix.error_message error }))))));
    Tool.typed ~name:"delete_path" ~answer:delete_path_answer_jsonschema
      ~about:"Move a file or folder to the trash in .teaide/trash (nothing is deleted for good)." Changes
      { schema = read_file_jsonschema; of_json = read_file_of_json } delete_path_answer_to_json (fun { path = given_path } ->
        Result.map_error failure (Result.bind (editable given_path) (fun path -> Result.map (fun target -> { path; trash = target }) (trash root path))));
    Tool.typed ~name:"find_replace"
      ~about:
        "Show what replacing a text or regular expression in project files would change, without changing anything: the matches grouped by file with each \
         one's replacement, and each file's version for apply_replace." Reads { schema = find_replace_jsonschema; of_json = find_replace_of_json }
      (page_to_json replaced_to_json) (fun { pattern; replacement; paths; regex; ignore_case; whole_word; include_; exclude; cursor; limit } ->
        Result.map_error failure
          (paged ~limit ~cursor ~paths { pattern; replacement; regex; ignore_case; whole_word; include_; exclude } (fun query path text hits ->
               let shown index hit =
                 let { Files_search.index; line; column; before; text; after } = Files_search.found index hit in
                 { index; line; column; before; text; after; replacement = Files_search.replaced query hit }
               in
               { path; count = List.length hits; matches = first shown hits; version = sha256 text })));
    Tool.typed ~name:"apply_replace" ~answer:apply_replace_answer_jsonschema
      ~about:
        "Replace a text or regular expression in project files: in every file the query covers, or only in the files of only, each limited to some matches by \
         their index from find_replace and refused when its version changed." Changes { schema = apply_replace_jsonschema; of_json = apply_replace_of_json }
      apply_replace_answer_to_json (fun { pattern; replacement; paths = given_paths; regex; ignore_case; whole_word; include_; exclude; only } ->
        Result.map_error failure
          (let open Result.Syntax in
           let* query = Files_search.parse { pattern; replacement; regex; ignore_case; whole_word; include_; exclude } in
           let* scope = paths given_paths in
           let* reach = Files_search.reach only in
           let* targets =
             match reach with
             | Files_search.Everywhere ->
                 Ok
                   (List.map
                      (fun path -> { Files_search.path; version = None; selection = Every })
                      (Files_search.scope query (List.filter (within scope) (candidates ()))))
             | Listed targets ->
                 List.fold_right
                   (fun (target : Files_search.target) rest ->
                     let* rest = rest in
                     let+ path = editable target.path in
                     { target with path } :: rest)
                   targets (Ok [])
           in
           let* planned =
             List.fold_right
               (fun (target : Files_search.target) rest ->
                 let* rest = rest in
                 match (searchable target.path, target.version, reach) with
                 | None, _, Files_search.Everywhere -> Ok rest
                 | None, _, Listed _ -> Error (`Files (Vanished target.path))
                 | Some text, Some version, _ when sha256 text <> version -> Error (`Files (Conflict { path = target.path; version = sha256 text }))
                 | Some text, (Some _ | None), _ -> (
                     match Files_search.rewritten query target.selection text with
                     | _, 0 -> Ok rest
                     | after, count -> Ok ((target.path, after, count) :: rest)))
               targets (Ok [])
           in
           let+ changed =
             List.fold_right
               (fun (path, after, count) rest ->
                 let* rest = rest in
                 let+ version = write path after in
                 (path, count, version) :: rest)
               planned (Ok [])
           in
           {
             files = List.map (fun (path, count, version) -> { path; count; version }) changed;
             count = List.fold_left (fun total (_, count, _) -> total + count) 0 changed;
           }));

    Tool.typed ~name:"file_info" ~answer:file_info_answer_jsonschema ~about:"Size, line count, language, modification time and version (sha256) of a file."
      Reads { schema = read_file_jsonschema; of_json = read_file_of_json } file_info_answer_to_json (fun { path = given_path } ->
        Result.map_error failure
          (Result.bind (inside given_path) (fun path ->
               match (Unix.stat (Filename.concat root path), read path) with
               | exception Unix.Unix_error (error, _, _) -> Error (`Files (Unreadable { path; report = Unix.error_message error }))
               | exception Sys_error report -> Error (`Files (Unreadable { path; report }))
               | stat, text ->
                   let t = Unix.gmtime stat.st_mtime in
                   let breaks = List.length (String.split_on_char '\n' text) - 1 in
                   Ok
                     {
                       path;
                       size = stat.st_size;
                       lines = (if text = "" || String.ends_with ~suffix:"\n" text then breaks else breaks + 1);
                       language = language path;
                       modified = Printf.sprintf "%04d-%02d-%02dT%02d:%02d:%02dZ" (t.tm_year + 1900) (t.tm_mon + 1) t.tm_mday t.tm_hour t.tm_min t.tm_sec;
                       version = sha256 text;
                     })));
  ]
