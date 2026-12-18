type place = Loopback | Local_network | Internet
type t = Secure of { host : string; port : int; place : place } | Plain of { host : string; port : int }

let of_string text =
  let digits word = word <> "" && String.for_all (function '0' .. '9' -> true | _ -> false) word in
  let place host =
    let labels = String.split_on_char '.' host in
    let last = List.nth labels (List.length labels - 1) in
    let octet label =
      match (label, digits label && String.length label <= 3) with
      | "0", _ -> Some 0
      | _, true when label.[0] <> '0' -> Option.bind (int_of_string_opt label) (fun octet -> match octet <= 255 with true -> Some octet | false -> None)
      | _, (true | false) -> None
    in
    match (labels, List.filter_map octet labels) with
    | _ when host = "" || String.length host > 253 || List.mem "" labels || not (String.for_all (function 'a' .. 'z' | '0' .. '9' | '.' | '-' -> true | _ -> false) host) -> None
    | [ _; _; _; _ ], [ a; b; _; _ ] -> (
        match (a, b) with
        | 0, _ -> None
        | 127, _ -> Some Loopback
        | 10, _ | 192, 168 | 169, 254 -> Some Local_network
        | 172, b when b >= 16 && b <= 31 -> Some Local_network
        | 100, b when b >= 64 && b <= 127 -> Some Local_network
        | _ -> Some Internet)
    | _ when digits last -> None
    | [ "localhost" ], _ -> Some Loopback
    | [ _ ], _ -> Some Local_network
    | _ when String.equal last "localhost" -> Some Loopback
    | _ when List.mem last [ "local"; "internal"; "lan" ] || String.ends_with ~suffix:".home.arpa" host -> Some Local_network
    | _ -> Some Internet
  in
  List.find_map
    (fun (scheme, standard) ->
      Option.bind
        (match String.starts_with ~prefix:scheme text with true -> Some (String.sub text (String.length scheme) (String.length text - String.length scheme)) | false -> None)
        (fun rest ->
          let rest = match String.ends_with ~suffix:"/" rest with true -> String.sub rest 0 (String.length rest - 1) | false -> rest in
          let host, port =
            match String.rindex_opt rest ':' with
            | Some at ->
                let port = String.sub rest (at + 1) (String.length rest - at - 1) in
                (String.sub rest 0 at, match digits port && String.length port <= 5 with true -> int_of_string_opt port | false -> None)
            | None -> (rest, Some standard)
          in
          let host = String.lowercase_ascii host in
          match (scheme, place host, port) with
          | _, _, Some port when port < 1 || port > 65535 -> None
          | "https://", Some place, Some port -> Some (Secure { host; port; place })
          | "http://", Some (Loopback | Local_network), Some port -> Some (Plain { host; port })
          | _, (Some (Loopback | Local_network | Internet) | None), (Some _ | None) -> None))
    [ ("https://", 443); ("http://", 80) ]

let authority = function
  | Secure { host; port = 443; _ } | Plain { host; port = 80 } -> host
  | Secure { host; port; _ } | Plain { host; port } -> Printf.sprintf "%s:%d" host port

let to_string t = (match t with Secure _ -> "https://" | Plain _ -> "http://") ^ authority t
let to_json t = `String (to_string t)
let of_json name json = Decode.parsed name ~expected:"an origin such as https://cloud.example.com or http://127.0.0.1:8080" of_string (Decode.string name json)
