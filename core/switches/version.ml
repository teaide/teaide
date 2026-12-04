type t = { major : int; minor : int; patch : int }

let of_string text =
  let leading part =
    let rec span i = if i < String.length part && part.[i] >= '0' && part.[i] <= '9' then span (i + 1) else i in
    int_of_string_opt (String.sub part 0 (span 0))
  in
  let release = List.hd (String.split_on_char '+' (List.hd (String.split_on_char '~' (String.trim text)))) in
  match List.map leading (String.split_on_char '.' release) with
  | [ Some major ] -> Some { major; minor = 0; patch = 0 }
  | [ Some major; Some minor ] -> Some { major; minor; patch = 0 }
  | Some major :: Some minor :: Some patch :: _ -> Some { major; minor; patch }
  | _ -> None

let to_string { major; minor; patch } = Printf.sprintf "%d.%d.%d" major minor patch
let compare a b = Stdlib.compare (a.major, a.minor, a.patch) (b.major, b.minor, b.patch)
