type t = string [@@deriving eq]

let of_string text =
  let domain = String.lowercase_ascii text in
  let label_char = function 'a' .. 'z' | '0' .. '9' | '-' -> true | _ -> false in
  let labels = String.split_on_char '.' domain in
  match
    String.length domain <= 253
    && List.compare_length_with labels 2 >= 0
    && List.for_all (fun label -> String.length label >= 1 && String.length label <= 63 && String.for_all label_char label) labels
  with
  | true -> Some domain
  | false -> None

let to_string t = t
let of_json name json = Decode.parsed name ~expected:"a domain such as acme.example" of_string (Decode.string name json)
