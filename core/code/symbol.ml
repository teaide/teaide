type t = { name : string; kind : string; detail : string; line : int; depth : int }
type file = { path : string; server : string; symbols : t list }

let files answer =
  let open Yojson.Safe.Util in
  let text key json = Option.value ~default:"" (to_string_option (member key json)) in
  let number key json = Option.value ~default:0 (to_int_option (member key json)) in
  List.filter_map
    (fun file ->
      match (to_string_option (member "path" file), to_string_option (member "server" file), member "symbols" file) with
      | Some path, Some server, `List symbols ->
          Some
            {
              path;
              server;
              symbols =
                List.filteri
                  (fun at _ -> at < 1000)
                  (List.filter_map
                     (fun symbol ->
                       match (text "name" symbol, number "line" symbol) with
                       | "", _ -> None
                       | _, line when line < 1 -> None
                       | name, line ->
                           Some
                             {
                               name;
                               kind = text "kind" symbol;
                               detail = List.hd (String.split_on_char '\n' (String.trim (text "detail" symbol)));
                               line;
                               depth = number "depth" symbol;
                             })
                     symbols);
            }
      | _ -> None)
    (match member "files" answer with `List files -> files | _ -> [])
