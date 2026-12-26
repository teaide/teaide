type t = { local : string; domain : Domain.t }

let of_string text =
  let trimmed = String.trim text in
  match String.split_on_char '@' trimmed with
  | [ local; domain ] -> (
      match String.length trimmed <= 254 && local <> "" && String.length local <= 64 && String.for_all (fun c -> Char.code c > 0x20 && Char.code c < 0x7f) local with
      | true -> Option.map (fun domain -> { local; domain }) (Domain.of_string domain)
      | false -> None)
  | _ -> None

let to_string { local; domain } = local ^ "@" ^ Domain.to_string domain
let domain t = t.domain
let of_json name json = Decode.parsed name ~expected:"an email address" of_string (Decode.string name json)
