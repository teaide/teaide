(** A place as editors show it: 1-based line and 1-based column in characters. *)
type place = { line : int; column : int }

(** A document's text and the byte offset where each of its lines starts. *)
type t = { text : string; starts : int array }

let of_string text =
  {
    text;
    starts = Array.of_list (List.rev (Seq.fold_left (fun starts (i, c) -> if c = '\n' then (i + 1) :: starts else starts) [ 0 ] (String.to_seqi text)));
  }

let walk t row target =
  let finish = if row + 1 < Array.length t.starts then t.starts.(row + 1) - 1 else String.length t.text in
  let rec go byte chars units =
    let reached = match target with `Characters n -> chars >= n | `Units n -> units >= n in
    if reached || byte >= finish then (byte, chars, units)
    else
      let decoded = String.get_utf_8_uchar t.text byte in
      go
        (byte + Uchar.utf_decode_length decoded)
        (chars + 1)
        (units + if Uchar.to_int (Uchar.utf_decode_uchar decoded) >= 0x10000 then 2 else 1)
  in
  go t.starts.(row) 0 0

let coordinates position =
  ( Option.value ~default:0 (Lsp_json.number (Lsp_json.member "line" position)),
    Option.value ~default:0 (Lsp_json.number (Lsp_json.member "character" position)) )

let position t { line; column } =
  let row = line - 1 in
  let character =
    if row >= 0 && row < Array.length t.starts then
      let _, chars, units = walk t row (`Characters (column - 1)) in
      units + max 0 (column - 1 - chars)
    else column - 1
  in
  `Assoc [ ("line", `Int (max 0 row)); ("character", `Int (max 0 character)) ]

let place t position =
  let row, character = coordinates position in
  if row >= 0 && row < Array.length t.starts then
    let _, chars, units = walk t row (`Units character) in
    { line = row + 1; column = chars + 1 + max 0 (character - units) }
  else { line = row + 1; column = character + 1 }

let line t number =
  if number >= 1 && number <= Array.length t.starts then
    let start = t.starts.(number - 1) in
    let finish = if number < Array.length t.starts then t.starts.(number) - 1 else String.length t.text in
    let finish = if finish > start && t.text.[finish - 1] = '\r' then finish - 1 else finish in
    String.sub t.text start (finish - start)
  else ""

let before t { line; column } =
  if line >= 1 && line <= Array.length t.starts then
    let byte, _, _ = walk t (line - 1) (`Characters (column - 1)) in
    String.sub t.text t.starts.(line - 1) (byte - t.starts.(line - 1))
  else ""

let spliced t replacements =
  let replacements = List.stable_sort (fun (a, _, _) (b, _, _) -> compare a b) replacements in
  let buffer = Buffer.create (String.length t.text) in
  let cursor =
    List.fold_left
      (fun cursor (start, finish, text) ->
        let start = max start cursor in
        Buffer.add_string buffer (String.sub t.text cursor (start - cursor));
        Buffer.add_string buffer text;
        max start finish)
      0 replacements
  in
  Buffer.add_string buffer (String.sub t.text cursor (String.length t.text - cursor));
  Buffer.contents buffer

let byte t row target =
  if row < 0 then 0
  else if row >= Array.length t.starts then String.length t.text
  else
    let byte, _, _ = walk t row target in
    byte

let apply t edits =
  let offset position =
    let row, character = coordinates position in
    byte t row (`Units character)
  in
  spliced t
    (List.map
       (fun edit ->
         let range = Lsp_json.member "range" edit in
         (offset (Lsp_json.member "start" range), offset (Lsp_json.member "end" range), Lsp_json.text (Lsp_json.member "newText" edit)))
       edits)

let replaced t edits =
  let offset { line; column } = byte t (line - 1) (`Characters (column - 1)) in
  spliced t (List.map (fun (start, finish, text) -> (offset start, offset finish, text)) edits)
