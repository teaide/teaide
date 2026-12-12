type t = string

let of_string text =
  let trimmed = String.trim text in
  match String.length trimmed with
  | length when length >= 1 && length <= 64 && String.is_valid_utf_8 trimmed && String.for_all (fun c -> Char.code c >= 0x20 && c <> '\x7f') trimmed ->
      Some trimmed
  | _ -> None

let to_string t = t
let equal left right = String.equal left right
let to_json t = `String t
let of_json name json = Decode.parsed name ~expected:"a name of 1 to 64 bytes, no control characters" of_string (Decode.string name json)
