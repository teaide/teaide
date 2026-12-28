let slug text =
  let kept = String.map (fun c -> match Char.lowercase_ascii c with ('a' .. 'z' | '0' .. '9') as c -> c | _ -> ' ') text in
  match List.filter (fun word -> String.length word > 0) (String.split_on_char ' ' kept) with [] -> None | words -> Some (String.concat "-" words)

let free ~taken wanted =
  let path name = String.split_on_char '/' (String.lowercase_ascii name) in
  let rec meets one other =
    match (one, other) with
    | [], _ | _, [] -> true
    | one :: ones, other :: others -> String.equal one other && meets ones others
  in
  let taken = List.map path taken in
  let clashes name = List.exists (meets (path name)) taken in
  let rec from count =
    let name = Printf.sprintf "%s-%d" wanted count in
    match clashes name with true -> from (count + 1) | false -> name
  in
  match clashes wanted with true -> from 2 | false -> wanted
