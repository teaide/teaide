(** Why an http call failed. *)
type error =
  | Not_loopback of string  (** Requests go only to this machine: http://127.0.0.1, localhost or [::1]. *)
  | Header_malformed of string  (** A header line without a colon. *)
  | Unreachable of { url : string; status : int; report : string }  (** curl's exit status and its report. *)
  | Curl_missing

let failure = function
  | (`Tool _ | `Files _) as wrong -> Files.failure wrong
  | `Http (Not_loopback url) -> { Tool.code = "not_loopback"; id = `String url; text = "Requests go only to this machine (127.0.0.1, localhost, [::1]): " ^ url }
  | `Http (Header_malformed line) -> { Tool.code = "header_malformed"; id = `String line; text = "A header needs a colon: " ^ line }
  | `Http (Unreachable { url; status; report }) ->
      {
        Tool.code = "unreachable";
        id = `Assoc [ ("url", `String url); ("status", `Int status); ("report", `String report) ];
        text = Printf.sprintf "No answer from %s: %s" url report;
      }
  | `Http Curl_missing -> { Tool.code = "curl_missing"; id = `Null; text = "curl is not on PATH" }

let http () =
  let root = Sys.getcwd () in
  let loopback url =
    match List.find_opt (fun prefix -> String.starts_with ~prefix url) [ "http://127.0.0.1"; "http://localhost"; "http://[::1]" ] with
    | Some prefix when String.length url = String.length prefix || String.contains ":/?" url.[String.length prefix] -> Ok url
    | Some _ | None -> Error (`Http (Not_loopback url))
  in
  let headers text =
    List.fold_right
      (fun line rest ->
        Result.bind rest (fun rest ->
            match String.index_opt line ':' with
            | Some at -> Ok ((String.trim (String.sub line 0 at), String.trim (String.sub line (at + 1) (String.length line - at - 1))) :: rest)
            | None -> Error (`Http (Header_malformed line))))
      (List.filter (fun line -> String.trim line <> "") (String.split_on_char '\n' text))
      (Ok [])
  in
  let files start keep =
    let rec walk relative found =
      let absolute = if relative = "" then root else Filename.concat root relative in
      match Sys.is_directory absolute with
      | exception Sys_error _ -> found
      | true ->
          let names = try Sys.readdir absolute with Sys_error _ -> [||] in
          Array.sort compare names;
          Array.fold_left
            (fun found name ->
              if name = "" || name.[0] = '.' || name.[0] = '_' || name = "node_modules" then found
              else walk (if relative = "" then name else Filename.concat relative name) found)
            found names
      | false when keep relative -> (relative, try In_channel.with_open_bin absolute In_channel.input_all with Sys_error _ -> "") :: found
      | false -> found
    in
    List.rev (walk start [])
  in
  let routes start =
    List.concat_map
      (fun (file, text) -> List.map (fun route -> (file, route)) (Http_routes.routes text))
      (files start (fun relative -> Filename.check_suffix relative ".ml"))
  in
  let described file (route : Http_routes.route) =
    `Assoc
      [
        ("method", `String route.meth);
        ("path", `String route.path);
        ("file", `String file);
        ("line", `Int route.line);
        ("column", `Int route.column);
        ("handler", `String route.handler);
      ]
  in
  let request meth url sent body =
    match Ocaml.located "curl" with
    | None -> Error (`Http Curl_missing)
    | Some curl ->
        let scratch name = Filename.temp_file "teaide-http-" name in
        let head = scratch ".head" and answer = scratch ".body" and given = scratch ".sent" in
        Out_channel.with_open_bin given (fun channel -> output_string channel (Option.value ~default:"" body));
        let finally () = List.iter (fun file -> try Sys.remove file with Sys_error _ -> ()) [ head; answer; given ] in
        Fun.protect ~finally (fun () ->
            Result.bind
              (Result.map_error
                 (fun _ -> `Http (Unreachable { url; status = 127; report = "curl did not start" }))
                 (Ocaml.run curl
                    ([ "-sS"; "-X"; meth; "-D"; head; "-o"; answer; "-w"; "%{http_code} %{time_total}"; "--max-time"; "30" ]
                    @ List.concat_map (fun (name, value) -> [ "-H"; name ^ ": " ^ value ]) sent
                    @ Option.fold ~none:[] ~some:(fun _ -> [ "--data-binary"; "@" ^ given ]) body
                    @ [ "--"; url ])))
              (fun (status, output) ->
                if status <> 0 then Error (`Http (Unreachable { url; status; report = String.trim output }))
                else
                  let read file = try In_channel.with_open_bin file In_channel.input_all with Sys_error _ -> "" in
                  let blocks =
                    List.filter
                      (fun block -> String.trim block <> "")
                      (Str.split (Str.regexp "\r?\n\r?\n") (read head))
                  in
                  let last = Option.value ~default:"" (List.nth_opt blocks (List.length blocks - 1)) in
                  let lines = List.map String.trim (String.split_on_char '\n' last) in
                  let reason =
                    match lines with
                    | status :: _ -> ( match String.split_on_char ' ' status with _ :: _ :: words -> String.concat " " words | _ -> "")
                    | [] -> ""
                  in
                  let code, seconds =
                    match String.split_on_char ' ' (String.trim output) with
                    | [ code; seconds ] -> (Option.value ~default:0 (int_of_string_opt code), Option.value ~default:0. (float_of_string_opt seconds))
                    | _ -> (0, 0.)
                  in
                  let body = read answer in
                  let limit = 64 * 1024 in
                  Ok
                    (`Assoc
                       [
                         ("status", `Int code);
                         ("reason", `String reason);
                         ( "headers",
                           `List
                             (List.filter_map
                                (fun line ->
                                  Option.map
                                    (fun at ->
                                      `Assoc
                                        [
                                          ("name", `String (String.sub line 0 at));
                                          ("value", `String (String.trim (String.sub line (at + 1) (String.length line - at - 1))));
                                        ])
                                    (String.index_opt line ':'))
                                (match lines with _ :: rest -> rest | [] -> [])) );
                         ("body", `String (Terminal.utf8 (if String.length body > limit then String.sub body 0 limit else body)));
                         ("bytes", `Int (String.length body));
                         ("ms", `Int (int_of_float (Float.round (seconds *. 1000.))));
                       ])))
  in
  [
      {
        By_fields.name = "http_request";
        about =
          "Send an HTTP request to the app running on this machine (http://127.0.0.1, localhost or [::1] only) and answer its status, \
           headers, body (the first 64 KB) and how long it took.";
        access = Tool.Changes;
        fields =
          [
            By_fields.required "url" `String "e.g. http://127.0.0.1:8080/echo/hello";
            By_fields.optional "method" (`Choice [ "GET"; "POST"; "PUT"; "PATCH"; "DELETE"; "HEAD"; "OPTIONS" ]) "GET by default";
            By_fields.optional "headers" `String "One \"Name: value\" per line";
            By_fields.optional "body" `String "The request body";
          ];
        run =
          (fun arguments ->
            Result.map_error failure
              (Result.bind (Result.bind (By_fields.argument arguments "url") loopback) (fun url ->
                   Result.bind (headers (Option.value ~default:"" (By_fields.text arguments "headers"))) (fun sent ->
                       request (String.uppercase_ascii (Option.value ~default:"GET" (By_fields.text arguments "method"))) url sent (By_fields.text arguments "body")))));
      };
      {
        name = "http_routes";
        about =
          "The routes the project's Dream routers declare (Dream.get, post, … inside Dream.router and Dream.scope), each with its \
           method, full path, file, line and handler.";
        access = Tool.Reads;
        fields = [ By_fields.optional "path" `String "A folder or file to look in; the whole project by default" ];
        run =
          (fun arguments ->
            Result.map_error failure
              (Result.map
                 (fun start -> `Assoc [ ("routes", `List (List.map (fun (file, route) -> described file route) (routes start))) ])
                 (Option.fold ~none:(Ok "") ~some:Files.inside (By_fields.text arguments "path"))));
      };
      {
        name = "http_route_tests";
        about =
          "Which tests reach each Dream route: for every route, the test files (under a test or tests folder, cram .t files, \
           *_test.ml and test_*.ml) that are named after its file or folder (reach named) or mention its path up to the first \
           parameter (needle; none for / and paths that start with a parameter) (reach mentions), with how often they mention \
           it; a route no test reaches has an empty tests list.";
        access = Tool.Reads;
        fields = [ By_fields.optional "path" `String "A folder or file whose routes to check; the whole project by default" ];
        run =
          (fun arguments ->
            Result.map_error failure
              (Result.map
                 (fun start ->
                   let tests =
                     files ""
                       (fun relative ->
                         let parts = String.split_on_char '/' relative in
                         let name = Filename.basename relative in
                         Filename.check_suffix name ".t"
                         || (List.exists (Filename.check_suffix name) [ ".ml"; ".re" ]
                            && (List.exists (fun part -> part = "test" || part = "tests") parts
                               || Filename.check_suffix name "_test.ml"
                               || String.starts_with ~prefix:"test_" name)))
                   in
                   let counted needle text =
                     let rec from at found =
                       match Str.search_forward (Str.regexp_string needle) text at with
                       | hit -> from (hit + String.length needle) (found + 1)
                       | exception Not_found -> found
                     in
                     from 0 0
                   in
                   `Assoc
                     [
                       ( "routes",
                         `List
                           (List.map
                              (fun (file, (route : Http_routes.route)) ->
                                let needle = Http_routes.needle route.path in
                                let segments = List.map Filename.remove_extension (String.split_on_char '/' file) in
                                let reaching =
                                  List.filter_map
                                    (fun (path, text) ->
                                      let mentions = Option.fold ~none:0 ~some:(fun needle -> counted needle text) needle in
                                      let reach =
                                        match (List.mem (Filename.remove_extension (Filename.basename path)) segments, mentions) with
                                        | true, _ -> Some "named"
                                        | false, 0 -> None
                                        | false, _ -> Some "mentions"
                                      in
                                      Option.map
                                        (fun reach -> `Assoc [ ("path", `String path); ("reach", `String reach); ("mentions", `Int mentions) ])
                                        reach)
                                    tests
                                in
                                match described file route with
                                | `Assoc fields ->
                                    `Assoc (fields @ [ ("needle", Option.fold ~none:`Null ~some:(fun needle -> `String needle) needle); ("tests", `List reaching) ])
                                | other -> other)
                              (routes start)) );
                     ])
                 (Option.fold ~none:(Ok "") ~some:Files.inside (By_fields.text arguments "path"))));
      };
  ]

let servers : (string * (unit -> By_fields.t list)) list = [ ("http", http) ]
