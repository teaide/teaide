(** A place as editors show it: 1-based line and 1-based column in characters. *)
type place = { line : int; column : int }

(** A document's text and the byte offset where each of its lines starts. *)
type t = { text : string; starts : int array }

let of_string text =
  let starts =
    Seq.fold_left
      (fun starts (i, c) ->
        match c with
        | '\r' when i + 1 < String.length text && text.[i + 1] = '\n' -> starts
        | '\r' | '\n' -> (i + 1) :: starts
        | _ -> starts)
      [ 0 ] (String.to_seqi text)
  in
  { text; starts = Array.of_list (List.rev starts) }

let finish t row =
  if row + 1 < Array.length t.starts then
    let next = t.starts.(row + 1) in
    if next >= 2 && String.sub t.text (next - 2) 2 = "\r\n" then next - 2 else next - 1
  else String.length t.text

let walk t row target =
  let finish = finish t row in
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
    String.sub t.text start (finish t (number - 1) - start)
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

let changed t text =
  let old_length = String.length t.text and new_length = String.length text in
  let boundary text at = at <= 0 || at >= String.length text || Char.code text.[at] land 0xC0 <> 0x80 in
  let rec back text at = if boundary text at then at else back text (at - 1) in
  let rec common_prefix at = if at < old_length && at < new_length && t.text.[at] = text.[at] then common_prefix (at + 1) else at in
  let crlf at = at > 0 && at < old_length && t.text.[at - 1] = '\r' && t.text.[at] = '\n' in
  let prefix = back t.text (common_prefix 0) in
  let prefix = if crlf prefix then prefix - 1 else prefix in
  let limit = min old_length new_length - prefix in
  let rec common_suffix at =
    if at < limit && t.text.[old_length - 1 - at] = text.[new_length - 1 - at] then common_suffix (at + 1) else at
  in
  let rec settled suffix =
    if suffix > 0 && not (boundary t.text (old_length - suffix) && boundary text (new_length - suffix)) then settled (suffix - 1)
    else suffix
  in
  let suffix = settled (common_suffix 0) in
  let suffix = if crlf (old_length - suffix) then suffix - 1 else suffix in
  let at byte =
    let rec row low high = if low >= high then low else
        let middle = (low + high + 1) / 2 in
        if t.starts.(middle) <= byte then row middle high else row low (middle - 1)
    in
    let found = row 0 (Array.length t.starts - 1) in
    let _, _, units =
      walk t found (`Characters (List.length (List.of_seq (Seq.filter (fun c -> Char.code c land 0xC0 <> 0x80) (String.to_seq (String.sub t.text t.starts.(found) (byte - t.starts.(found))))))))
    in
    `Assoc [ ("line", `Int found); ("character", `Int units) ]
  in
  `Assoc
    [
      ("range", `Assoc [ ("start", at prefix); ("end", at (old_length - suffix)) ]);
      ("text", `String (String.sub text prefix (new_length - suffix - prefix)));
    ]
