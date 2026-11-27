type t = Page of string | File of string | Widget of string
type reach = Loopback | Elsewhere

let reach url =
  let lowered = String.lowercase_ascii url in
  let rest =
    List.find_map
      (fun scheme -> if String.starts_with ~prefix:scheme lowered then Some (String.sub lowered (String.length scheme) (String.length lowered - String.length scheme)) else None)
      [ "http://"; "https://"; "ws://"; "wss://" ]
  in
  Option.fold ~none:Elsewhere
    ~some:(fun rest ->
      let authority = List.hd (String.split_on_char '#' (List.hd (String.split_on_char '?' (List.hd (String.split_on_char '/' rest))))) in
      let host, port =
        match String.starts_with ~prefix:"[" authority with
        | true -> (
            match String.index_opt authority ']' with
            | Some close -> (String.sub authority 0 (close + 1), String.sub authority (close + 1) (String.length authority - close - 1))
            | None -> (authority, ""))
        | false -> (
            match String.index_opt authority ':' with
            | Some colon -> (String.sub authority 0 colon, String.sub authority colon (String.length authority - colon))
            | None -> (authority, ""))
      in
      let port_ok =
        match port with
        | "" -> true
        | port when String.length port >= 2 && port.[0] = ':' && String.for_all (function '0' .. '9' -> true | _ -> false) (String.sub port 1 (String.length port - 1)) ->
            Option.fold ~none:false ~some:(fun number -> number >= 1 && number <= 65535) (int_of_string_opt (String.sub port 1 (String.length port - 1)))
        | _ -> false
      in
      let loopback_v4 =
        match String.split_on_char '.' host with
        | [ "127"; b; c; d ] ->
            List.for_all
              (fun part -> String.length part >= 1 && String.length part <= 3 && String.for_all (function '0' .. '9' -> true | _ -> false) part && int_of_string part <= 255)
              [ b; c; d ]
        | _ -> false
      in
      match (String.contains authority '@', host, port_ok) with
      | false, ("localhost" | "[::1]"), true -> Loopback
      | false, _, true when loopback_v4 -> Loopback
      | _ -> Elsewhere)
    rest

let page url = match (reach url, String.starts_with ~prefix:"ws" (String.lowercase_ascii url)) with Loopback, false -> Some (Page url) | _ -> None

let file path =
  let parts = String.split_on_char '/' path in
  match path = "" || path.[0] = '/' || String.contains path '\\' || String.contains path '\x00' || List.exists (fun part -> part = "" || part = "." || part = "..") parts with
  | true -> None
  | false -> Some (File path)

let widget name =
  match String.length name > 0 && name.[0] >= 'A' && name.[0] <= 'Z' && String.for_all (function 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' -> true | _ -> false) name with
  | true -> Some (Widget name)
  | false -> None

let describe = function Page url -> url | File path -> path | Widget name -> "widget " ^ name
