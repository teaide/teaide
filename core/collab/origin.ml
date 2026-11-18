type t = string
type refusal = Not_https | Not_bare | No_host

let parse text =
  let scheme = String.lowercase_ascii (String.sub text 0 (min 8 (String.length text))) in
  match scheme with
  | "https://" -> (
      match String.lowercase_ascii (String.sub text 8 (String.length text - 8)) with
      | "" -> Error (`Origin No_host)
      | host when String.exists (fun c -> List.mem c [ '/'; '?'; '#'; '@'; ' ' ]) host -> Error (`Origin Not_bare)
      | host -> Ok (scheme ^ host))
  | _ -> Error (`Origin Not_https)

let matches t sent = if String.equal t sent then Some t else None
let to_string t = t
