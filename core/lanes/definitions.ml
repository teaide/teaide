type language = Ocaml | Elm

(** One definition: its key (its name and which of that name it is), its name, and its text with its line ends. *)
type chunk = { key : string; name : string; text : string }

type t = chunk list
type merged = Merged of { text : string; ours : string list; theirs : string list } | Conflicted of string list

let language path =
  List.find_map
    (fun (suffix, language) -> if Filename.check_suffix path suffix then Some language else None)
    [ (".ml", Ocaml); (".mli", Ocaml); (".elm", Elm) ]

let of_text language text =
  let commented line = List.exists (fun prefix -> String.starts_with ~prefix line) (match language with Ocaml -> [ "(*" ] | Elm -> [ "{-"; "--" ]) in
  let lines text =
    let pieces = String.split_on_char '\n' text in
    let last = List.length pieces - 1 in
    List.filteri (fun at piece -> at < last || piece <> "") (List.mapi (fun at piece -> if at < last then piece ^ "\n" else piece) pieces) in
  let words line = List.filter (( <> ) "") (String.split_on_char ' ' (String.map (function '\t' | '\n' | '\r' -> ' ' | c -> c) line)) in
  let head line =
    match (String.length line, words line) with
    | 0, _ | _, [] -> None
    | _, first :: _ when String.contains " \t\r\n)]}|;" line.[0] || List.mem first [ "end"; "in"; "done"; "then"; "else"; "with" ] -> None
    | _, _ when commented line -> None
    | _, (("open" | "include" | "import" | "exposing") :: _ as all) -> Some (String.concat " " all)
    | _, all ->
        let named =
          List.filter (fun word -> not (List.mem word [ "let"; "rec"; "and"; "type"; "nonrec"; "module"; "class"; "exception"; "external"; "val"; "alias"; "port"; "effect"; "private"; "virtual" ])) all
        in
        Option.map
          (fun word -> List.hd (String.split_on_char '(' (List.hd (String.split_on_char ':' word))))
          (List.nth_opt named 0) in
  let open_chunk = { key = ""; name = ""; text = "" } in
  let finished, current, _ =
    List.fold_left
      (fun (done_, current, named) line ->
        match (head line, commented line && String.length line > 0, named) with
        | Some name, _, `Named -> (current :: done_, { open_chunk with name; text = line }, `Named)
        | Some name, _, `Unnamed -> (done_, { current with name; text = current.text ^ line }, `Named)
        | None, true, `Named -> (current :: done_, { open_chunk with text = line }, `Unnamed)
        | None, (true | false), (`Named | `Unnamed) -> (done_, { current with text = current.text ^ line }, named))
      ([], open_chunk, `Unnamed) (lines text)
  in
  let chunks = List.rev (current :: finished) in
  let joined =
    match language with
    | Ocaml -> chunks
    | Elm ->
        List.rev
          (List.fold_left
             (fun kept chunk ->
               match kept with
               | previous :: rest when previous.name = chunk.name && chunk.name <> "" -> { previous with text = previous.text ^ chunk.text } :: rest
               | _ -> chunk :: kept)
             [] chunks)
  in
  let keyed, _ =
    List.fold_left
      (fun (keyed, seen) chunk ->
        let times = Option.value ~default:0 (List.assoc_opt chunk.name seen) in
        (keyed @ [ { chunk with key = chunk.name ^ "\000" ^ string_of_int times } ], (chunk.name, times + 1) :: List.remove_assoc chunk.name seen))
      ([], []) (List.filter (fun chunk -> chunk.text <> "") joined)
  in
  keyed

let to_text t = String.concat "" (List.map (fun chunk -> chunk.text) t)
let text_of key t = Option.map (fun chunk -> chunk.text) (List.find_opt (fun chunk -> chunk.key = key) t)
let name_of key = List.hd (String.split_on_char '\000' key)

let changed ~before ~after =
  let keys = List.sort_uniq String.compare (List.map (fun chunk -> chunk.key) (before @ after)) in
  List.sort_uniq String.compare (List.filter_map (fun key -> if text_of key before <> text_of key after then Some (name_of key) else None) keys)

let merged language ~base ~ours ~theirs =
  let base = of_text language base and ours = of_text language ours and theirs = of_text language theirs in
  let order =
    List.fold_left
      (fun order (at, chunk) ->
        match List.mem chunk.key order with
        | true -> order
        | false -> (
            let before = List.rev (List.filteri (fun index _ -> index < at) (List.map (fun chunk -> chunk.key) theirs)) in
            match List.find_opt (fun key -> List.mem key order) before with
            | None -> chunk.key :: order
            | Some after ->
                List.concat_map (fun key -> if key = after then [ key; chunk.key ] else [ key ]) order))
      (List.map (fun chunk -> chunk.key) ours)
      (List.mapi (fun at chunk -> (at, chunk)) theirs)
  in
  let order = order @ List.filter (fun key -> not (List.mem key order)) (List.map (fun chunk -> chunk.key) base) in
  let decided =
    List.map
      (fun key ->
        let b = text_of key base and o = text_of key ours and t = text_of key theirs in
        match (o = b, t = b, o = t) with
        | true, true, _ -> (key, `Take o, `Neither)
        | true, false, _ -> (key, `Take t, `Theirs)
        | false, true, _ -> (key, `Take o, `Ours)
        | false, false, true -> (key, `Take o, `Both)
        | false, false, false -> (key, `Conflict, `Both))
      order
  in
  match List.filter_map (fun (key, choice, _) -> match choice with `Conflict -> Some (name_of key) | `Take _ -> None) decided with
  | _ :: _ as conflicted -> Conflicted (List.sort_uniq String.compare conflicted)
  | [] ->
      let kept = List.filter_map (fun (_, choice, _) -> match choice with `Take text -> text | `Conflict -> None) decided in
      let last = List.length kept - 1 in
      let text = String.concat "" (List.mapi (fun at text -> if at < last && not (String.ends_with ~suffix:"\n" text) then text ^ "\n" else text) kept) in
      let brought sides =
        List.sort_uniq String.compare
          (List.filter_map (fun (key, _, origin) -> if List.mem origin sides && name_of key <> "" then Some (name_of key) else None) decided)
      in
      Merged { text; ours = brought [ `Ours; `Both ]; theirs = brought [ `Theirs; `Both ] }
