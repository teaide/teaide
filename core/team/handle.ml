type t = string
type error = Malformed of string

let usable c = (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9')

let of_string text =
  let length = String.length text in
  if length >= 1 && length <= 39 && String.for_all (fun c -> usable c || c = '-') text && text.[0] <> '-' && text.[length - 1] <> '-' then Ok text
  else Error (`Handle (Malformed text))

let to_string t = t

let of_name name =
  let joined =
    String.concat "-"
      (List.filter (fun word -> word <> "") (String.split_on_char ' ' (String.map (fun c -> if usable c then c else ' ') (String.lowercase_ascii name))))
  in
  let rec strip text = if text <> "" && text.[String.length text - 1] = '-' then strip (String.sub text 0 (String.length text - 1)) else text in
  match strip (if String.length joined > 39 then String.sub joined 0 39 else joined) with "" -> "person" | handle -> handle

let numbered t n =
  let suffix = "-" ^ string_of_int n in
  let base = if String.length t + String.length suffix > 39 then String.sub t 0 (39 - String.length suffix) else t in
  let rec strip text = if text <> "" && text.[String.length text - 1] = '-' then strip (String.sub text 0 (String.length text - 1)) else text in
  match strip base with "" -> "person" ^ suffix | base -> base ^ suffix

let compare = String.compare
