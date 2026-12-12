type reach = Loopback | Lan | Public
type t = { reach : reach; host : Unix.inet_addr; port : int }

let make reach ~host ~port = match port with port when port >= 1 && port <= 65535 -> Some { reach; host; port } | _ -> None

let to_json { reach; host; port } =
  `Assoc
    [ ("reach", `String (match reach with Loopback -> "loopback" | Lan -> "lan" | Public -> "public")); ("host", `String (Unix.string_of_inet_addr host)); ("port", `Int port) ]

let of_json json =
  let ( let* ) = Result.bind in
  let* reach =
    Decode.parsed "reach" ~expected:"loopback, lan or public" (function "loopback" -> Some Loopback | "lan" -> Some Lan | "public" -> Some Public | _ -> None) (Decode.string "reach" json)
  in
  let* host =
    Decode.parsed "host" ~expected:"a numeric IP address"
      (fun text -> match Unix.inet_addr_of_string text with host -> Some host | exception Failure _ -> None)
      (Decode.string "host" json)
  in
  Decode.parsed "port" ~expected:"a port from 1 to 65535"
    (fun port -> match Float.is_integer port with true -> make reach ~host ~port:(int_of_float port) | false -> None)
    (Decode.number "port" json)
