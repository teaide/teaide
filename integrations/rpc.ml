let content text = `List [ `Assoc [ ("type", `String "text"); ("text", `String text) ] ]
let said reason = `Assoc [ ("content", content reason); ("isError", `Bool true) ]

let refused (failure : Tool.failure) =
  `Assoc
    [
      ("content", content failure.text);
      ("structuredContent", `Assoc [ ("error", `Assoc [ ("code", `String failure.code); ("id", failure.id) ]) ]);
      ("isError", `Bool true);
    ]

let serve ~name ~failure tools =
  let respond id result = print_endline (Yojson.Safe.to_string (`Assoc [ ("jsonrpc", `String "2.0"); ("id", id); result ])) in
  let failed id code message = respond id ("error", `Assoc [ ("code", `Int code); ("message", `String message) ]) in
  let called id params =
    let open Yojson.Safe.Util in
    let tool = to_string_option (member "name" params) in
    let arguments = match member "arguments" params with `Null -> `Assoc [] | given -> given in
    match Option.bind tool (fun tool -> List.find_opt (fun (t : _ Tool.t) -> t.name = tool) tools) with
    | None -> failed id (-32602) ("Нет инструмента " ^ Option.value ~default:"" tool)
    | Some tool ->
        respond id
          ( "result",
            match tool.run arguments with
            | Ok structured ->
                `Assoc
                  [ ("content", content (Yojson.Safe.to_string structured)); ("structuredContent", structured); ("isError", `Bool false) ]
            | Error reason -> failure reason )
  in
  let rec loop () =
    match In_channel.input_line stdin with
    | None -> ()
    | Some line ->
        (match Yojson.Safe.from_string line with
        | exception Yojson.Json_error _ -> failed `Null (-32700) "Не JSON"
        | message -> (
            let open Yojson.Safe.Util in
            let id = member "id" message and params = member "params" message in
            match (to_string_option (member "method" message), id) with
            | _, `Null -> ()
            | Some "initialize", _ ->
                respond id
                  ( "result",
                    `Assoc
                      [
                        ("protocolVersion", `String "2025-06-18");
                        ("capabilities", `Assoc [ ("tools", `Assoc []) ]);
                        ("serverInfo", `Assoc [ ("name", `String ("teaide-" ^ name)); ("version", `String "0.1") ]);
                      ] )
            | Some "ping", _ -> respond id ("result", `Assoc [])
            | Some "tools/list", _ -> respond id ("result", `Assoc [ ("tools", `List (List.map Tool.listed tools)) ])
            | Some "tools/call", _ -> called id params
            | Some other, _ -> failed id (-32601) ("Нет метода " ^ other)
            | None, _ -> failed id (-32600) "Нет метода"));
        flush stdout;
        loop ()
  in
  loop ()
