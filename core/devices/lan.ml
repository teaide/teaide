type t = { octets : int * int * int * int; port : int option }
type refusal = Not_ipv4 | Not_private | Bad_port

let parse text =
  let host, port =
    match String.index_opt text ':' with
    | None -> (text, Ok None)
    | Some at ->
        ( String.sub text 0 at,
          Option.fold ~none:(Error (`Lan Bad_port))
            ~some:(fun port -> if port >= 1 && port <= 65535 then Ok (Some port) else Error (`Lan Bad_port))
            (int_of_string_opt (String.sub text (at + 1) (String.length text - at - 1))) )
  in
  let octet part =
    Option.bind
      (if part <> "" && String.for_all (fun c -> c >= '0' && c <= '9') part then int_of_string_opt part else None)
      (fun value -> if value <= 255 then Some value else None)
  in
  match List.map octet (String.split_on_char '.' (String.trim host)) with
  | [ Some a; Some b; Some c; Some d ] ->
      let private_ = a = 10 || (a = 172 && b >= 16 && b <= 31) || (a = 192 && b = 168) || (a = 100 && b >= 64 && b <= 127) in
      if private_ then Result.map (fun port -> { octets = (a, b, c, d); port }) port else Error (`Lan Not_private)
  | _ -> Error (`Lan Not_ipv4)

let address { octets = a, b, c, d; _ } = Unix.inet_addr_of_string (Printf.sprintf "%d.%d.%d.%d" a b c d)
let port t = t.port
let origin { octets = a, b, c, d; _ } ~port = Printf.sprintf "http://%d.%d.%d.%d:%d" a b c d port
