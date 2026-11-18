type t = { bytes : string; mutable at : int }
type error = Truncated | Oversized | Unknown_tag of int | Leftover of int

exception Stop of error

let run bytes read =
  let cursor = { bytes; at = 0 } in
  match read cursor with
  | value when cursor.at = String.length bytes -> Ok value
  | _ -> Error (`Decoder (Leftover (String.length bytes - cursor.at)))
  | exception Stop error -> Error (`Decoder error)

let uint8 t =
  if t.at >= String.length t.bytes then raise (Stop Truncated);
  let byte = Char.code t.bytes.[t.at] in
  t.at <- t.at + 1;
  byte

let varuint t =
  let rec more number shift =
    if shift > 49 then raise (Stop Oversized);
    let byte = uint8 t in
    let number = number lor ((byte land 0x7f) lsl shift) in
    if byte < 0x80 then number else more number (shift + 7)
  in
  more 0 0

let skip t length =
  if length < 0 || length > String.length t.bytes - t.at then raise (Stop Truncated);
  t.at <- t.at + length

let var_bytes t =
  let length = varuint t in
  let start = t.at in
  skip t length;
  String.sub t.bytes start length

let unknown tag = raise (Stop (Unknown_tag tag))

let any t =
  let rec value depth =
    if depth > 64 then raise (Stop Oversized);
    match uint8 t with
    | 127 | 126 | 121 | 120 -> ()
    | 125 ->
        let rec rest byte = if byte >= 0x80 then rest (uint8 t) in
        rest (uint8 t)
    | 124 -> skip t 4
    | 123 | 122 -> skip t 8
    | 119 | 116 -> skip t (varuint t)
    | 118 ->
        for _ = 1 to varuint t do
          skip t (varuint t);
          value (depth + 1)
        done
    | 117 ->
        for _ = 1 to varuint t do
          value (depth + 1)
        done
    | tag -> unknown tag
  in
  value 0
