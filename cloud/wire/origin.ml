type t = { host : string; port : int }

let of_string text =
  let scheme = "http://" in
  match String.starts_with ~prefix:scheme text with
  | false -> None
  | true -> (
      let rest = String.sub text (String.length scheme) (String.length text - String.length scheme) in
      let rest = match String.ends_with ~suffix:"/" rest with true -> String.sub rest 0 (String.length rest - 1) | false -> rest in
      let host_char = function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '.' | '-' -> true | _ -> false in
      let split =
        match String.rindex_opt rest ':' with
        | Some at -> Option.map (fun port -> (String.sub rest 0 at, port)) (int_of_string_opt (String.sub rest (at + 1) (String.length rest - at - 1)))
        | None -> Some (rest, 80)
      in
      match split with
      | Some (host, port) when host <> "" && String.length host <= 253 && String.for_all host_char host && port >= 1 && port <= 65535 -> Some { host; port }
      | Some _ | None -> None)

let to_string { host; port } = Printf.sprintf "http://%s:%d" host port
let to_json t = `String (to_string t)
let of_json name json = Decode.parsed name ~expected:"an origin such as http://127.0.0.1:8080" of_string (Decode.string name json)
