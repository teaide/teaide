let () =
  let worlds = [ ("kaiten", Kaiten.world); ("taxonomy", Taxonomy.world) ] in
  let named = Option.value ~default:"kaiten" (Sys.getenv_opt "TEAIDE_DEMO_WORLD") in
  match (Array.to_list Sys.argv, List.assoc_opt named worlds) with
  | [ _; "catalog" ], _ -> print_string Catalog_json.text
  | _, None ->
      prerr_endline ("unknown TEAIDE_DEMO_WORLD " ^ named ^ ", expected " ^ String.concat "|" (List.map fst worlds));
      exit 2
  | arguments, Some world -> (
      let root = Sys.getcwd () in
      let servers =
        [ ("workspace", fun () -> Files.tools root); ("git", fun () -> Git.tools root) ]
        @ Demo.servers world @ Demo_work.servers world @ Demo_ops.servers world @ Lsp.servers @ Terminal.servers @ Debug.servers @ Telemetry_server.servers
      in
      match arguments with
      | [ _; name ] when List.mem_assoc name servers -> Rpc.serve ~name ((List.assoc name servers) ())
      | _ ->
          prerr_endline ("usage: teaide-mcp catalog|" ^ String.concat "|" (List.map fst servers));
          exit 2)
