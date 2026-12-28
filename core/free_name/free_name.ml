let slug text =
  let kept = String.map (fun c -> match Char.lowercase_ascii c with ('a' .. 'z' | '0' .. '9') as c -> c | _ -> ' ') text in
  match List.filter (fun word -> String.length word > 0) (String.split_on_char ' ' kept) with [] -> None | words -> Some (String.concat "-" words)

let free ~taken wanted =
  let taken = List.map String.lowercase_ascii taken in
  let clashes name =
    let name = String.lowercase_ascii name in
    List.exists (fun known -> String.equal known name || String.starts_with ~prefix:(name ^ "/") known || String.starts_with ~prefix:(known ^ "/") name) taken
  in
  let rec from count =
    let name = Printf.sprintf "%s-%d" wanted count in
    match clashes name with true -> from (count + 1) | false -> name
  in
  match clashes wanted with true -> from 2 | false -> wanted
