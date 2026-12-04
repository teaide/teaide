module Paths = Map.Make (String)

type served = { server : string; symbols : Symbol.t list }
type entry = { path : string; outline : Outline.t option; served : served option }
type source = Lexical | Server of string
type definition = { path : string; line : int; kind : string; detail : string; source : source; references : int }
type error = Unwritable of string

(** What a text gives: its outline, the symbols a server gave for it, and its words with how often each comes. *)
type analysis = { outline : Outline.t option; served : served option; words : (string * int) list }

(** A definition as found, before its references are counted: the name it has and how deep it is nested. *)
type candidate = { called : string; depth : int; definition : definition }

(** A file as it was read: its size and time then, when it was read, and its hash. *)
type kept = { size : int; mtime : float; read_at : float; hash : string }

(** The files by path, what each hash gives, and how often each word comes across the files. *)
type t = { root : string; files : kept Paths.t; analyses : analysis Paths.t; counts : (string, int) Hashtbl.t }

let unread = "-"
let nothing = { outline = None; served = None; words = [] }
let folder root = List.fold_left Filename.concat root [ ".teaide"; "index" ]

let refreshed t =
  let analysed path text =
    let counts = Hashtbl.create 256 and n = String.length text in
    let starts = function 'a' .. 'z' | 'A' .. 'Z' | '_' -> true | _ -> false in
    let continues c = starts c || match c with '0' .. '9' | '\'' -> true | _ -> false in
    let rec from at =
      match at < n && starts text.[at] && (at = 0 || not (continues text.[at - 1])) with
      | false -> ( match at < n with true -> from (at + 1) | false -> ())
      | true ->
          let rec stop k = match k < n && continues text.[k] with true -> stop (k + 1) | false -> k in
          let finish = stop at in
          (match finish - at with
          | length when length >= 2 && length <= 64 ->
              let word = String.sub text at length in
              Hashtbl.replace counts word (1 + Option.value ~default:0 (Hashtbl.find_opt counts word))
          | _ -> ());
          from finish
    in
    from 0;
    let most = List.sort (fun (one, many) (other, more) -> compare (more, one) (many, other)) (Hashtbl.fold (fun word count found -> (word, count) :: found) counts []) in
    {
      outline = Option.map (fun language -> Outline.read language text) (Language.of_path path);
      served = None;
      words = List.sort compare (List.filteri (fun at _ -> at < 2000) most);
    }
  in
  let files, analyses =
    List.fold_left
      (fun (files, analyses) path ->
        let known hash = List.find_map (Paths.find_opt hash) [ analyses; t.analyses ] in
        match Unix.stat (Filename.concat t.root path) with
        | exception Unix.Unix_error _ -> (files, analyses)
        | { st_size = size; st_mtime = mtime; _ } -> (
            match (Paths.find_opt path t.files, Option.bind (Paths.find_opt path t.files) (fun kept -> known kept.hash)) with
            | Some kept, Some analysis when kept.size = size && kept.mtime = mtime && mtime < kept.read_at -. 1. -> (Paths.add path kept files, Paths.add kept.hash analysis analyses)
            | _ -> (
                let read_at = Unix.gettimeofday () in
                match size > 1_048_576 with
                | true -> (Paths.add path { size; mtime; read_at; hash = unread } files, Paths.add unread nothing analyses)
                | false -> (
                    match In_channel.with_open_bin (Filename.concat t.root path) In_channel.input_all with
                    | exception Sys_error _ -> (files, analyses)
                    | text ->
                        let hash = Digest.to_hex (Digest.string (String.lowercase_ascii (Filename.extension path) ^ "\000" ^ text)) in
                        (Paths.add path { size; mtime; read_at; hash } files, Paths.add hash (Option.value ~default:(analysed path text) (known hash)) analyses)))))
      (Paths.empty, Paths.empty)
      (List.filteri (fun at _ -> at < 20_000) (Files.listed t.root))
  in
  let counts = Hashtbl.create 4096 in
  Paths.iter
    (fun _ kept ->
      Option.iter
        (fun analysis -> List.iter (fun (word, count) -> Hashtbl.replace counts word (count + Option.value ~default:0 (Hashtbl.find_opt counts word))) analysis.words)
        (Paths.find_opt kept.hash analyses))
    files;
  { t with files; analyses; counts }

let built root = refreshed { root; files = Paths.empty; analyses = Paths.empty; counts = Hashtbl.create 0 }
let grafted t ~onto = refreshed { t with root = onto; files = Paths.empty }

let object_name hash analysis =
  Option.fold ~none:(hash ^ ".json")
    ~some:(fun served -> hash ^ "." ^ String.map (function ('a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' | '_') as c -> c | _ -> '_') served.server ^ ".json")
    analysis.served

let object_path root hash name = List.fold_left Filename.concat (folder root) [ "objects"; String.sub hash 0 2; name ]

let loaded root =
  let open Yojson.Safe.Util in
  let listed json = match json with `List items -> items | _ -> [] in
  let analysis json =
    {
      outline =
        Option.map
          (fun outline ->
            {
              Outline.module_name = to_string_option (member "module" outline);
              definitions =
                List.map
                  (function
                    | `List [ `String name; `Int line; `String signature ] -> { Outline.name; line; signature }
                    | other -> raise (Type_error ("not a definition", other)))
                  (listed (member "definitions" outline));
            })
          (match member "outline" json with `Null -> None | outline -> Some outline);
      served =
        Option.map
          (fun served ->
            {
              server = to_string (member "server" served);
              symbols =
                List.map
                  (function
                    | `List [ `String name; `String kind; `String detail; `Int line; `Int depth ] -> { Symbol.name; kind; detail; line; depth }
                    | other -> raise (Type_error ("not a symbol", other)))
                  (listed (member "symbols" served));
            })
          (match member "served" json with `Null -> None | served -> Some served);
      words = List.map (function `List [ `String word; `Int count ] -> (word, count) | other -> raise (Type_error ("not a word", other))) (listed (member "words" json));
    }
  in
  match Yojson.Safe.from_file (Filename.concat (folder root) "tree.json") with
  | exception (Sys_error _ | Yojson.Json_error _) -> built root
  | tree when member "format" tree <> `Int 1 -> built root
  | tree -> (
      match
        List.map
          (function
            | `List [ `String path; `String hash; `Int size; (`Float _ | `Int _) as mtime; (`Float _ | `Int _) as read_at; server ] ->
                (path, { size; mtime = to_number mtime; read_at = to_number read_at; hash }, to_string_option server)
            | other -> raise (Type_error ("not a file", other)))
          (listed (member "files" tree))
      with
      | exception Type_error _ -> built root
      | files ->
          let analyses =
            List.fold_left
              (fun analyses (_, kept, server) ->
                match (kept.hash = unread, Paths.mem kept.hash analyses) with
                | true, _ -> Paths.add unread nothing analyses
                | false, true -> analyses
                | false, false -> (
                    let named = object_name kept.hash { nothing with served = Option.map (fun server -> { server; symbols = [] }) server } in
                    match analysis (Yojson.Safe.from_file (object_path root kept.hash named)) with
                    | exception (Sys_error _ | Yojson.Json_error _ | Type_error _) -> analyses
                    | read -> Paths.add kept.hash read analyses))
              Paths.empty files
          in
          refreshed { root; files = List.fold_left (fun known (path, kept, _) -> Paths.add path kept known) Paths.empty files; analyses; counts = Hashtbl.create 0 })

let hash t = Digest.to_hex (Digest.string (String.concat "" (List.map (fun (path, kept) -> path ^ "\000" ^ kept.hash ^ "\n") (Paths.bindings t.files))))

let saved t =
  let written file text =
    let temporary = file ^ ".tmp" in
    Out_channel.with_open_bin temporary (fun channel -> Out_channel.output_string channel text);
    Sys.rename temporary file
  in
  let rec made directory = match Sys.file_exists directory with true -> () | false -> made (Filename.dirname directory); Sys.mkdir directory 0o755 in
  let wanted = Paths.fold (fun hash analysis found -> match hash = unread with true -> found | false -> (hash, object_name hash analysis, analysis) :: found) t.analyses [] in
  let json analysis =
    `Assoc
      [
        ( "outline",
          Option.fold ~none:`Null
            ~some:(fun (outline : Outline.t) ->
              `Assoc
                [
                  ("module", Option.fold ~none:`Null ~some:(fun name -> `String name) outline.module_name);
                  ("definitions", `List (List.map (fun (definition : Outline.definition) -> `List [ `String definition.name; `Int definition.line; `String definition.signature ]) outline.definitions));
                ])
            analysis.outline );
        ( "served",
          Option.fold ~none:`Null
            ~some:(fun served ->
              `Assoc
                [
                  ("server", `String served.server);
                  ( "symbols",
                    `List (List.map (fun (symbol : Symbol.t) -> `List [ `String symbol.name; `String symbol.kind; `String symbol.detail; `Int symbol.line; `Int symbol.depth ]) served.symbols) );
                ])
            analysis.served );
        ("words", `List (List.map (fun (word, count) -> `List [ `String word; `Int count ]) analysis.words));
      ]
  in
  match
    List.iter
      (fun (hash, name, analysis) ->
        let file = object_path t.root hash name in
        match Sys.file_exists file with
        | true -> ()
        | false ->
            made (Filename.dirname file);
            written file (Yojson.Safe.to_string (json analysis)))
      wanted;
    made (folder t.root);
    written
      (Filename.concat (folder t.root) "tree.json")
      (Yojson.Safe.to_string
         (`Assoc
            [
              ("format", `Int 1);
              ("root", `String (hash t));
              ( "files",
                `List
                  (List.map
                     (fun (path, kept) ->
                       `List
                         [
                           `String path;
                           `String kept.hash;
                           `Int kept.size;
                           `Float kept.mtime;
                           `Float kept.read_at;
                           Option.fold ~none:`Null ~some:(fun served -> `String served.server) (Option.bind (Paths.find_opt kept.hash t.analyses) (fun analysis -> analysis.served));
                         ])
                     (Paths.bindings t.files)) );
            ]));
    let names = Hashtbl.create (List.length wanted) in
    List.iter (fun (_, name, _) -> Hashtbl.replace names name ()) wanted;
    let objects = Filename.concat (folder t.root) "objects" in
    Array.iter
      (fun shard ->
        let directory = Filename.concat objects shard in
        Array.iter (fun name -> match Hashtbl.mem names name with true -> () | false -> Sys.remove (Filename.concat directory name)) (Sys.readdir directory))
      (match Sys.readdir objects with exception Sys_error _ -> [||] | shards -> shards)
  with
  | () -> Ok ()
  | exception Sys_error report -> Error (`Index (Unwritable report))

let root t = t.root

let entries t =
  List.map
    (fun (path, kept) ->
      let analysis = Option.value ~default:nothing (Paths.find_opt kept.hash t.analyses) in
      { path; outline = analysis.outline; served = analysis.served })
    (Paths.bindings t.files)

let unserved t =
  List.filter_map
    (fun (path, kept) ->
      match (kept.hash = unread, Option.bind (Language.of_path path) Language.server, Option.bind (Paths.find_opt kept.hash t.analyses) (fun analysis -> analysis.served)) with
      | false, Some _, None -> Some (path, kept.hash)
      | _, _, _ -> None)
    (Paths.bindings t.files)

let served t ~hash (file : Symbol.file) =
  match Paths.find_opt file.path t.files with
  | Some kept when kept.hash = hash && hash <> unread ->
      { t with analyses = Paths.update hash (Option.map (fun analysis -> { analysis with served = Some { server = file.server; symbols = file.symbols } })) t.analyses }
  | Some _ | None -> t

let references t name = max 0 (Option.value ~default:0 (Hashtbl.find_opt t.counts name) - 1)

let named t =
  List.concat_map
    (fun (path, kept) ->
      Option.fold ~none:[]
        ~some:(fun analysis ->
          match (analysis.served, analysis.outline) with
          | Some served, _ ->
              List.map
                (fun (symbol : Symbol.t) ->
                  {
                    called = symbol.name;
                    depth = symbol.depth;
                    definition = { path; line = symbol.line; kind = symbol.kind; detail = symbol.detail; source = Server served.server; references = 0 };
                  })
                served.symbols
          | None, Some outline ->
              List.map
                (fun (definition : Outline.definition) ->
                  let kind =
                    List.fold_left
                      (fun kind word ->
                        match (kind, word) with
                        | Some _, _ -> kind
                        | None, ("let" | "val" | "external" | "const" | "var") -> Some "value"
                        | None, ("def" | "fn" | "func" | "function") -> Some "function"
                        | None, ("type" | "interface" | "struct" | "enum" | "trait") -> Some "type"
                        | None, ("module" | "package" | "mod") -> Some "module"
                        | None, ("class" | "exception") -> Some word
                        | None, _ -> None)
                      None
                      (List.filteri (fun at _ -> at < 3) (String.split_on_char ' ' definition.signature))
                  in
                  {
                    called = definition.name;
                    depth = 0;
                    definition = { path; line = definition.line; kind = Option.value ~default:"definition" kind; detail = definition.signature; source = Lexical; references = 0 };
                  })
                outline.definitions
          | None, None -> [])
        (Paths.find_opt kept.hash t.analyses))
    (Paths.bindings t.files)

let definitions t name =
  let last, qualifier =
    match String.rindex_opt name '.' with
    | Some dot -> (String.sub name (dot + 1) (String.length name - dot - 1), Some (String.sub name 0 dot))
    | None -> (name, None)
  in
  let every = named t in
  let matched same = List.filter (fun candidate -> same candidate.called) every in
  let found = match matched (String.equal last) with [] -> matched (fun called -> String.lowercase_ascii called = String.lowercase_ascii last) | found -> found in
  let outside path =
    Option.fold ~none:0
      ~some:(fun qualifier ->
        let wanted = String.capitalize_ascii (Option.fold ~none:qualifier ~some:(fun dot -> String.sub qualifier (dot + 1) (String.length qualifier - dot - 1)) (String.rindex_opt qualifier '.')) in
        match String.capitalize_ascii (Filename.remove_extension (Filename.basename path)) = wanted with true -> 0 | false -> 1)
      qualifier
  in
  let interface path = match Filename.extension path with ".mli" | ".rei" -> 1 | _ -> 0 in
  List.map
    (fun (_, candidate) -> { candidate.definition with references = references t candidate.called })
    (List.sort
       (fun (one, _) (other, _) -> compare one other)
       (List.map (fun candidate -> ((outside candidate.definition.path, candidate.depth, interface candidate.definition.path, candidate.definition.path, candidate.definition.line), candidate)) found))

let relevance t text =
  let lowered = String.lowercase_ascii text in
  let holds name =
    let name = String.lowercase_ascii name and n = String.length lowered in
    let rec at k = k + n <= String.length name && (String.sub name k n = lowered || at (k + 1)) in
    n > 0 && at 0
  in
  let score = Hashtbl.create 64 in
  List.iter
    (fun candidate ->
      let given = match candidate.called = text with true -> 3 | false -> ( match holds candidate.called with true -> 2 | false -> 0) in
      let path = candidate.definition.path in
      Hashtbl.replace score path (max given (Option.value ~default:0 (Hashtbl.find_opt score path))))
    (named t);
  List.filter_map
    (fun (path, kept) ->
      let used = Option.fold ~none:0 ~some:(fun analysis -> match List.mem_assoc text analysis.words with true -> 1 | false -> 0) (Paths.find_opt kept.hash t.analyses) in
      match max used (Option.value ~default:0 (Hashtbl.find_opt score path)) with 0 -> None | best -> Some (path, best))
    (Paths.bindings t.files)
