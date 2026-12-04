type query = Name of string | Words of string
type kind = Definition | Use | Text
type hit = { path : string; line : int; snippet : string; kind : kind }
type staged = Written of { path : string; text : string } | Deleted of string
type engine = Ripgrep of string | Scan
type t = { hits : hit list; more : int }

let query text =
  let text = String.trim text in
  let word = function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '.' | '\'' | '$' -> true | _ -> false in
  match (text, String.for_all word text) with
  | "", _ -> None
  | _, true when not (String.contains "0123456789.'" text.[0]) -> Some (Name text)
  | _, (true | false) -> Some (Words text)

let engine () =
  Option.fold ~none:Scan ~some:(fun (ran : Program.t) -> match ran.code with 0 -> Ripgrep "rg" | _ -> Scan) (Program.run "rg" [ "--version" ])

let run engine ~index ~staged ~glob ~limit query =
  let root = Index.root index in
  let per_file = 20 in
  let needle = match query with Name name | Words name -> name in
  let sensitive = match query with Name _ -> `Sensitive | Words text -> ( match String.exists (function 'A' .. 'Z' -> true | _ -> false) text with true -> `Sensitive | false -> `Insensitive) in
  let lowered text = match sensitive with `Sensitive -> text | `Insensitive -> String.lowercase_ascii text in
  let wordy c = match c with 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' -> true | c -> Char.code c >= 128 in
  let matching line =
    let line' = lowered line and needle' = lowered needle in
    let n = String.length needle' and length = String.length line' in
    let rec from at =
      at + n <= length
      && ((String.sub line' at n = needle'
          && match query with Words _ -> true | Name _ -> (at = 0 || not (wordy line'.[at - 1])) && (at + n = length || not (wordy line'.[at + n])))
         || from (at + 1))
    in
    n > 0 && from 0
  in
  let scanned path text =
    match String.contains (String.sub text 0 (min 8000 (String.length text))) '\000' with
    | true -> []
    | false ->
        List.filteri (fun at _ -> at < per_file)
          (List.filter_map Fun.id (List.mapi (fun at line -> match matching line with true -> Some (path, at + 1, line) | false -> None) (String.split_on_char '\n' text)))
  in
  let globbed path = Option.fold ~none:true ~some:(fun glob -> Assist.Glob.test glob path = `Match) glob in
  let staged_path = function Written { path; _ } | Deleted path -> path in
  let found =
    match engine with
    | Scan ->
        List.concat_map
          (fun path -> match In_channel.with_open_bin (Filename.concat root path) In_channel.input_all with exception Sys_error _ -> [] | text -> scanned path text)
          (List.filter globbed (Files.listed root))
    | Ripgrep program ->
        let prefix = Filename.concat root "" in
        Option.fold ~none:[]
          ~some:(fun ({ out; _ } : Program.t) ->
            List.filter_map
              (fun record ->
                match String.index_opt record '\000' with
                | None -> None
                | Some nul -> (
                    let path = String.sub record 0 nul and rest = String.sub record (nul + 1) (String.length record - nul - 1) in
                    let path = match String.starts_with ~prefix path with true -> String.sub path (String.length prefix) (String.length path - String.length prefix) | false -> path in
                    match String.index_opt rest ':' with
                    | None -> None
                    | Some colon ->
                        Option.map (fun line -> (path, line, String.sub rest (colon + 1) (String.length rest - colon - 1))) (int_of_string_opt (String.sub rest 0 colon))))
              (String.split_on_char '\n' out))
          (Program.run program
             ([ "--no-config"; "--line-number"; "--no-heading"; "--with-filename"; "--null"; "--color"; "never"; "--hidden"; "--no-ignore-dot"; "--no-ignore-parent"; "--fixed-strings"; "--max-count"; string_of_int per_file ]
             @ [ "--glob"; "!.git"; "--glob"; "!.teaide" ]
             @ (match query with Name _ -> [ "--word-regexp"; "--case-sensitive" ] | Words _ -> ( match sensitive with `Sensitive -> [ "--case-sensitive" ] | `Insensitive -> [ "--ignore-case" ]))
             @ Option.fold ~none:[] ~some:(fun glob -> [ "--glob"; Assist.Glob.text glob ]) glob
             @ [ "-e"; needle; "--"; prefix ]))
  in
  let found =
    List.filter (fun (path, _, _) -> not (List.exists (fun change -> staged_path change = path) staged)) found
    @ List.concat_map (function Written { path; text } when globbed path -> scanned path text | Written _ | Deleted _ -> []) staged
  in
  let text_of path =
    Option.fold
      ~none:(match In_channel.with_open_bin (Filename.concat root path) In_channel.input_all with exception Sys_error _ -> "" | text -> text)
      ~some:Fun.id
      (List.find_map (function Written { path = written; text } when written = path -> Some text | Written _ | Deleted _ -> None) staged)
  in
  let last = match String.rindex_opt needle '.' with Some dot -> String.sub needle (dot + 1) (String.length needle - dot - 1) | None -> needle in
  let indexed =
    match query with
    | Words _ -> []
    | Name _ ->
        List.filter_map
          (fun (definition : Index.definition) ->
            match List.exists (fun change -> staged_path change = definition.path) staged with true -> None | false -> Some (definition.path, definition.line))
          (Index.definitions index needle)
  in
  let relevant = Hashtbl.create 64 in
  List.iter (fun (path, score) -> Hashtbl.replace relevant path score) (Index.relevance index (match query with Name _ -> last | Words text -> text));
  let defined = Hashtbl.create 16 in
  let definitions path =
    match Hashtbl.find_opt defined path with
    | Some lines -> lines
    | None ->
        let lines =
          Option.fold ~none:[]
            ~some:(fun language ->
              List.filter_map
                (fun (definition : Outline.definition) -> match definition.name = last with true -> Some definition.line | false -> None)
                (Outline.read language (text_of path)).definitions)
            (Language.of_path path)
        in
        Hashtbl.replace defined path lines;
        lines
  in
  let snippet line =
    let line = String.trim line in
    match String.length line <= 200 with
    | true -> line
    | false ->
        let rec boundary at = match at > 0 && Char.code line.[at] land 0xC0 = 0x80 with true -> boundary (at - 1) | false -> at in
        String.sub line 0 (boundary 197) ^ "..."
  in
  let hits =
    List.map
      (fun (path, line, text) ->
        {
          path;
          line;
          snippet = snippet text;
          kind =
            (match query with
            | Words _ -> Text
            | Name _ -> ( match List.mem (path, line) indexed || List.mem line (definitions path) with true -> Definition | false -> Use));
        })
      (List.filteri (fun at _ -> at < 2000) found)
  in
  let rank = function Definition -> 0 | Use | Text -> 1 in
  let weight path = - Option.value ~default:0 (Hashtbl.find_opt relevant path) in
  let sorted = List.sort_uniq (fun one other -> compare (rank one.kind, weight one.path, one.path, one.line) (rank other.kind, weight other.path, other.path, other.line)) hits in
  let shown = List.filteri (fun at _ -> at < max 0 limit) sorted in
  { hits = shown; more = max 0 (List.length found - List.length shown) }

let json t =
  `Assoc
    [
      ( "hits",
        `List
          (List.map
             (fun hit ->
               `Assoc
                 [
                   ("file", `String hit.path);
                   ("line", `Int hit.line);
                   ("snippet", `String hit.snippet);
                   ("kind", `String (match hit.kind with Definition -> "definition" | Use -> "use" | Text -> "text"));
                 ])
             t.hits) );
      ("more", `Int t.more);
    ]
