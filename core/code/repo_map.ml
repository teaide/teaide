type t = { text : string; shown : int; files : int }

(** One entry of the map: its file, the interface beside an OCaml implementation, its module, the definitions it shows
    (each name and its line, best first), the server they came from, and how often the project uses its most used one. *)
type entry = {
  path : string;
  interface : string option;
  module_name : string option;
  definitions : (string * string) list;
  server : string option;
  used : int;
}

let tokens text = (String.length text + 3) / 4

let ranked_entries index history ~goal =
  let indexed = Index.entries index in
  let by_path = Hashtbl.create (List.length indexed) in
  List.iter (fun (entry : Index.entry) -> Hashtbl.replace by_path entry.path entry) indexed;
  let entries =
    List.filter_map
      (fun (entry : Index.entry) ->
        let made interface (shown : Index.entry) =
          let outlined = Option.fold ~none:[] ~some:(fun (outline : Outline.t) -> outline.definitions) shown.outline in
          let definitions, server =
            Option.fold
              ~none:(List.map (fun (definition : Outline.definition) -> (definition.name, definition.signature)) outlined, None)
              ~some:(fun (served : Index.served) ->
                let clipped line =
                  match String.length line <= 160 with
                  | true -> line
                  | false ->
                      let rec boundary at = match at > 0 && Char.code line.[at] land 0xC0 = 0x80 with true -> boundary (at - 1) | false -> at in
                      String.sub line 0 (boundary 157) ^ "..."
                in
                let tops =
                  List.fold_left
                    (fun kept (symbol : Symbol.t) -> match symbol.depth = 0 && not (List.exists (fun (known : Symbol.t) -> known.name = symbol.name) kept) with true -> symbol :: kept | false -> kept)
                    [] served.symbols
                in
                ( List.map
                    (fun ((symbol : Symbol.t), _) ->
                      ( symbol.name,
                        Option.value
                          ~default:(clipped (match symbol.detail with "" -> symbol.kind ^ " " ^ symbol.name | detail -> symbol.name ^ " : " ^ detail))
                          (List.find_map (fun (definition : Outline.definition) -> match definition.name = symbol.name with true -> Some definition.signature | false -> None) outlined) ))
                    (List.sort
                       (fun ((one : Symbol.t), many) ((other : Symbol.t), more) -> compare (more, one.line, one.name) (many, other.line, other.name))
                       (List.map (fun (symbol : Symbol.t) -> (symbol, Index.references index symbol.name)) tops)),
                  Some served.server ))
              shown.served
          in
          Some
            {
              path = entry.path;
              interface;
              module_name = Option.bind shown.outline (fun (outline : Outline.t) -> outline.module_name);
              definitions;
              server;
              used = List.fold_left (fun most (name, _) -> max most (Index.references index name)) 0 definitions;
            }
        in
        match (Filename.extension entry.path, Hashtbl.find_opt by_path (entry.path ^ "i"), Hashtbl.mem by_path (Filename.remove_extension entry.path ^ ".ml")) with
        | ".ml", Some (interface : Index.entry), _ -> made (Some interface.path) interface
        | ".mli", _, true -> None
        | _, _, _ -> made None entry)
      indexed
  in
  let words =
    List.filter (( <> ) "")
      (String.split_on_char ' '
         (String.map
            (function ('a' .. 'z' | '0' .. '9' | '_' | '.' | '/' | '-' | '\'') as c -> c | 'A' .. 'Z' as c -> Char.lowercase_ascii c | _ -> ' ')
            goal))
  in
  let words = words @ List.map (fun word -> String.concat "" (String.split_on_char '\'' word)) words in
  let heard = Hashtbl.create 16 in
  List.iter (fun word -> Hashtbl.replace heard word ()) words;
  let said word = String.length word >= 3 && Hashtbl.mem heard (String.lowercase_ascii word) in
  let parts text = List.filter said (String.split_on_char ' ' (String.map (function '_' | '-' | '.' | '/' -> ' ' | c -> c) (String.lowercase_ascii text))) in
  let paths entry = entry.path :: Option.to_list entry.interface in
  let score entry =
    let named =
      List.fold_left max 0
        (List.map
           (fun path ->
             match (Hashtbl.mem heard (String.lowercase_ascii path), Hashtbl.mem heard (String.lowercase_ascii (Filename.basename path))) with
             | true, _ -> 10_000
             | false, true -> 5_000
             | false, false -> 0)
           (paths entry))
    in
    let stem = Filename.remove_extension (Filename.basename entry.path) in
    let folders = match Filename.dirname entry.path with "." -> [] | folder -> String.split_on_char '/' folder in
    let defined = List.length (List.filter (fun (name, _) -> said name) entry.definitions) in
    let rec log2 n = match n <= 1 with true -> 0 | false -> 1 + log2 (n / 2) in
    named
    + (match said stem || Option.fold ~none:false ~some:said entry.module_name with true -> 120 | false -> 40 * List.length (parts stem))
    + (10 * List.length (List.filter said folders))
    + min 60 (15 * defined)
    + List.fold_left (fun best path -> max best (Option.fold ~none:0 ~some:(fun at -> max 0 (30 - at)) (History.recency history path))) 0 (paths entry)
    + min 20 (2 * List.fold_left (fun sum path -> sum + History.churn history path) 0 (paths entry))
    + min 40 (4 * log2 (1 + entry.used))
  in
  let depth entry = List.length (String.split_on_char '/' entry.path) in
  ( List.length indexed,
    List.sort_uniq compare (List.filter_map (fun entry -> entry.server) entries),
    List.exists (fun entry -> entry.server = None && entry.definitions <> []) entries,
    List.map snd
      (List.sort
         (fun (one, first) (other, second) ->
           match compare other one with 0 -> ( match compare (depth first) (depth second) with 0 -> compare first.path second.path | by -> by) | by -> by)
         (List.map (fun entry -> (score entry, entry)) entries)) )

let ranked index history ~goal =
  let _, _, _, entries = ranked_entries index history ~goal in
  List.concat_map (fun entry -> entry.path :: Option.to_list entry.interface) entries

let drawn index history ~goal ~budget =
  let files, servers, lexical, entries = ranked_entries index history ~goal in
  let room = 4 * max 0 budget in
  let source =
    match (servers, lexical) with
    | [], _ -> "lexical"
    | _ :: _, false -> "symbols from " ^ String.concat " and " servers
    | _ :: _, true -> "symbols from " ^ String.concat " and " servers ^ ", lexical for the rest"
  in
  let title = Printf.sprintf "Repository map (%s): %d files, nearest to this task first, each with its top-level definitions." source files in
  let fits used line = used + 1 + String.length line <= room in
  match String.length title <= room with
  | false -> { text = ""; shown = 0; files }
  | true ->
      let lines, _, shown =
        List.fold_left
          (fun (lines, used, shown) entry ->
            let header =
              String.concat ""
                ([ entry.path ]
                @ Option.fold ~none:[] ~some:(fun interface -> [ " (+ " ^ Filename.extension interface ^ ")" ]) entry.interface
                @ Option.fold ~none:[] ~some:(fun name -> [ " · module " ^ name ]) entry.module_name)
            in
            match fits used header with
            | false -> (lines, used, shown)
            | true ->
                let listed = List.filteri (fun at _ -> at < match shown < 3 with true -> 30 | false -> 12) entry.definitions in
                let rest = List.length entry.definitions - List.length listed in
                let wanted = List.map (fun (_, line) -> "  " ^ line) listed @ match rest with 0 -> [] | more -> [ Printf.sprintf "  ... and %d more" more ] in
                let taken, used =
                  List.fold_left
                    (fun (taken, used) line ->
                      match (taken, fits used line) with
                      | `Open kept, true -> (`Open (line :: kept), used + 1 + String.length line)
                      | `Open kept, false -> (`Full kept, used)
                      | `Full kept, _ -> (`Full kept, used))
                    (`Open [ header ], used + 1 + String.length header)
                    wanted
                in
                let kept = match taken with `Open kept | `Full kept -> kept in
                (kept @ lines, used, shown + 1))
          ([ title ], String.length title, 0)
          entries
      in
      { text = String.concat "\n" (List.rev lines); shown; files }
