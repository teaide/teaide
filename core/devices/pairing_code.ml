type t = string
type refusal = Malformed

let alphabet = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"

let mint random =
  let bits = String.fold_left (fun acc c -> (acc lsl 8) lor Char.code c) 0 (random 5) in
  String.init 8 (fun at -> alphabet.[(bits lsr (5 * (7 - at))) land 31])

let parse text =
  let folded =
    String.to_seq (String.uppercase_ascii text)
    |> Seq.filter (fun c -> not (List.mem c [ ' '; '-'; '\t' ]))
    |> Seq.map (function 'O' -> '0' | 'I' | 'L' -> '1' | c -> c)
    |> String.of_seq
  in
  if String.length folded = 8 && String.for_all (String.contains alphabet) folded then Ok folded
  else Error (`Pairing_code Malformed)

let to_string t = String.sub t 0 4 ^ "-" ^ String.sub t 4 4
let same t other = if Eqaf.equal t other then Some t else None
