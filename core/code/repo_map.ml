type t = { text : string; shown : int; files : int }

(** One entry of the map: its file, the interface beside an OCaml implementation, its module, and the definitions it
    shows. *)
type entry = { path : string; interface : string option; module_name : string option; definitions : Outline.definition list }

let tokens text = (String.length text + 3) / 4

let ranked_entries index history ~goal =
  let indexed = Index.entries index in
  let by_path = Hashtbl.create (List.length indexed) in
  List.iter (fun (entry : Index.entry) -> Hashtbl.replace by_path entry.path entry) indexed;
  let entries =
    List.filter_map
      (fun (entry : Index.entry) ->
        let made interface (outline : Outline.t option) =
          Some
            {
              path = entry.path;
              interface;
              module_name = Option.bind outline (fun (outline : Outline.t) -> outline.module_name);
              definitions = Option.fold ~none:[] ~some:(fun (outline : Outline.t) -> outline.definitions) outline;
            }
        in
        match (Filename.extension entry.path, Hashtbl.find_opt by_path (entry.path ^ "i"), Hashtbl.mem by_path (Filename.remove_extension entry.path ^ ".ml")) with
        | ".ml", Some (interface : Index.entry), _ -> made (Some interface.path) interface.outline
        | ".mli", _, true -> None
        | _, _, _ -> made None entry.outline)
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
    let defined = List.length (List.filter (fun (definition : Outline.definition) -> said definition.name) entry.definitions) in
    named
    + (match said stem || Option.fold ~none:false ~some:said entry.module_name with true -> 120 | false -> 40 * List.length (parts stem))
    + (10 * List.length (List.filter said folders))
    + min 60 (15 * defined)
    + List.fold_left (fun best path -> max best (Option.fold ~none:0 ~some:(fun at -> max 0 (30 - at)) (History.recency history path))) 0 (paths entry)
    + min 20 (2 * List.fold_left (fun sum path -> sum + History.churn history path) 0 (paths entry))
  in
  let depth entry = List.length (String.split_on_char '/' entry.path) in
  ( List.length indexed,
    List.map snd
      (List.sort
         (fun (one, first) (other, second) ->
           match compare other one with 0 -> ( match compare (depth first) (depth second) with 0 -> compare first.path second.path | by -> by) | by -> by)
         (List.map (fun entry -> (score entry, entry)) entries)) )

let ranked index history ~goal = List.concat_map (fun entry -> entry.path :: Option.to_list entry.interface) (snd (ranked_entries index history ~goal))

let drawn index history ~goal ~budget =
  let files, entries = ranked_entries index history ~goal in
  let room = 4 * max 0 budget in
  let title = Printf.sprintf "Repository map: %d files, nearest to this task first, each with its top-level definitions." files in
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
                let wanted = List.map (fun (definition : Outline.definition) -> "  " ^ definition.signature) listed @ match rest with 0 -> [] | more -> [ Printf.sprintf "  ... and %d more" more ] in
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
