type t = { local : string; domain : string }

let of_string text =
  let trimmed = String.trim text in
  let label_char = function 'a' .. 'z' | '0' .. '9' | '-' -> true | _ -> false in
  match String.split_on_char '@' trimmed with
  | [ local; domain ] ->
      let domain = String.lowercase_ascii domain in
      let labels = String.split_on_char '.' domain in
      let fits =
        String.length trimmed <= 254
        && local <> ""
        && String.length local <= 64
        && String.for_all (fun c -> Char.code c > 0x20 && Char.code c < 0x7f && c <> '@') local
        && List.length labels >= 2
        && List.for_all (fun label -> label <> "" && String.length label <= 63 && String.for_all label_char label) labels
      in
      (match fits with true -> Some { local; domain } | false -> None)
  | _ -> None

let to_string { local; domain } = local ^ "@" ^ domain
let domain t = t.domain
