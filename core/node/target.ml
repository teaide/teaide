type host = Name of string | Ipv4 of string | Ipv6 of string
type t = { user : string option; host : host; port : int option; path : string option }

type error =
  | Empty
  | Bad_user of string
  | Bad_host of string
  | Bad_port of string
  | Bad_path of string
  | Unbracketed_ipv6 of string

let all ok text = text <> "" && String.for_all ok text
let word c = match c with 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '.' | '_' | '-' -> true | _ -> false
let digit c = match c with '0' .. '9' -> true | _ -> false

let dotted text =
  match String.split_on_char '.' text with
  | [ _; _; _; _ ] as parts -> List.for_all (fun part -> all digit part && String.length part <= 3 && int_of_string part <= 255) parts
  | _ -> false

let make ?user ?port ?path host =
  let user =
    match user with
    | Some name when not (all word name) || name.[0] = '-' -> Error (`Target (Bad_user name))
    | known -> Ok known
  in
  let host =
    match host with
    | Name name when all word name && name.[0] <> '-' -> Ok (if dotted name then Ipv4 name else Name name)
    | Ipv4 address when dotted address -> Ok (Ipv4 address)
    | Ipv6 address
      when String.contains address ':'
           && String.for_all (fun c -> word c || c = ':' || c = '%') address
           && not (String.starts_with ~prefix:"-" address) ->
        Ok (Ipv6 address)
    | Name text | Ipv4 text | Ipv6 text -> Error (`Target (Bad_host text))
  in
  let port =
    match port with
    | Some number when number < 1 || number > 65535 -> Error (`Target (Bad_port (string_of_int number)))
    | known -> Ok known
  in
  let path =
    match path with
    | Some text
      when text = ""
           || String.exists (fun c -> Char.code c < 0x20 || Char.code c = 0x7f) text
           || String.starts_with ~prefix:"./" text
           || String.starts_with ~prefix:"/~" text
           || String.starts_with ~prefix:"/./" text ->
        Error (`Target (Bad_path text))
    | known -> Ok known
  in
  Result.bind user (fun user ->
      Result.bind host (fun host -> Result.bind port (fun port -> Result.map (fun path -> { user; host; port; path }) path)))

let parse text =
  let after prefix text =
    if String.starts_with ~prefix text then Some (String.sub text (String.length prefix) (String.length text - String.length prefix))
    else None
  in
  let cut at text = (String.sub text 0 at, String.sub text (at + 1) (String.length text - at - 1)) in
  let port_of text = if all digit text && String.length text <= 5 then Ok (int_of_string text) else Error (`Target (Bad_port text)) in
  let below_port path =
    match (after "/~" path, after "/./" path) with
    | Some _, _ -> String.sub path 1 (String.length path - 1)
    | None, Some rest -> rest
    | None, None -> path
  in
  let user_and rest =
    match List.fold_left (fun found c -> Option.fold ~none:found ~some:(min found) (String.index_opt rest c)) (String.length rest) [ '@'; ':'; '/'; '[' ] with
    | at when at < String.length rest && rest.[at] = '@' ->
        let user, rest = cut at rest in
        if user = "" then Error (`Target (Bad_user user)) else Ok (Some user, rest)
    | _ -> Ok (None, rest)
  in
  let host_and rest =
    match rest with
    | "" -> Error (`Target (Bad_host ""))
    | _ when rest.[0] = '[' ->
        Option.fold ~none:(Error (`Target (Bad_host rest)))
          ~some:(fun close ->
            let address = String.sub rest 1 (close - 1) in
            Ok (Ipv6 address, String.sub rest (close + 1) (String.length rest - close - 1)))
          (String.index_opt rest ']')
    | _ ->
        let stop =
          List.fold_left (fun found c -> Option.fold ~none:found ~some:(min found) (String.index_opt rest c)) (String.length rest) [ ':'; '/' ]
        in
        Ok (Name (String.sub rest 0 stop), String.sub rest stop (String.length rest - stop))
  in
  let built ?user ?port ?path host = make ?user ?port ?path host in
  match text with
  | "" -> Error (`Target Empty)
  | _ -> (
      let url = after "ssh://" text in
      let body = Option.value ~default:text url in
      Result.bind (user_and body) (fun (user, rest) ->
          Result.bind (host_and rest) (fun (host, rest) ->
              match (url, rest) with
              | _, "" -> built ?user host
              | Some _, _ when rest.[0] = '/' -> built ?user ~path:(below_port rest) host
              | Some _, _ when rest.[0] = ':' -> (
                  let rest = String.sub rest 1 (String.length rest - 1) in
                  match String.index_opt rest '/' with
                  | None -> Result.bind (port_of rest) (fun port -> built ?user ~port host)
                  | Some at ->
                      let port, path = cut at rest in
                      Result.bind (port_of port) (fun port -> built ?user ~port ~path:(below_port ("/" ^ path)) host))
              | None, _ when rest.[0] = ':' && String.length rest > 1 && rest.[1] = ':' ->
                  Error (`Target (Unbracketed_ipv6 text))
              | None, _ when rest.[0] = ':' -> (
                  let rest = String.sub rest 1 (String.length rest - 1) in
                  let digits = Option.value ~default:(String.length rest) (String.index_opt rest '/') in
                  match (rest, all digit (String.sub rest 0 digits)) with
                  | "", _ -> Error (`Target (Bad_path ""))
                  | _, true when digits = String.length rest -> Result.bind (port_of rest) (fun port -> built ?user ~port host)
                  | _, true ->
                      let port, path = cut digits rest in
                      Result.bind (port_of port) (fun port -> built ?user ~port ~path:(below_port ("/" ^ path)) host)
                  | _, false -> built ?user ~path:(Option.value ~default:rest (after "./" rest)) host)
              | _, _ -> Error (`Target (Bad_host rest)))))

let host_text t = match t.host with Name text | Ipv4 text | Ipv6 text -> text

let to_string t =
  let host = match t.host with Name text | Ipv4 text -> text | Ipv6 text -> "[" ^ text ^ "]" in
  let user = Option.fold ~none:"" ~some:(fun user -> user ^ "@") t.user in
  match (t.port, t.path) with
  | None, None -> user ^ host
  | Some port, None -> Printf.sprintf "%s%s:%d" user host port
  | Some port, Some path ->
      Printf.sprintf "%s%s:%d%s" user host port
        (if path.[0] = '/' then path else if path.[0] = '~' then "/" ^ path else "/./" ^ path)
  | None, Some path -> Printf.sprintf "%s%s:%s" user host (if digit path.[0] || path.[0] = ':' then "./" ^ path else path)

let key t = to_string { t with path = None }
let ssh t = Option.fold ~none:[] ~some:(fun port -> [ "-p"; string_of_int port ]) t.port @ Option.fold ~none:[] ~some:(fun user -> [ "-l"; user ]) t.user

let json_of_error error =
  let coded code text = `Assoc [ ("code", `String code); ("text", `String text) ] in
  match error with
  | Empty -> `Assoc [ ("code", `String "target_empty") ]
  | Bad_user text -> coded "bad_user" text
  | Bad_host text -> coded "bad_host" text
  | Bad_port text -> coded "bad_port" text
  | Bad_path text -> coded "bad_path" text
  | Unbracketed_ipv6 text -> coded "unbracketed_ipv6" text
