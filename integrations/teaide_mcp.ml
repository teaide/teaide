let () =
  let root = Sys.getcwd () in
  let servers =
    [
      ("workspace", fun () -> Files.tools root);
      ("git", fun () -> Git.tools root);
      ("slack", Demo.slack);
      ("jira", Demo.jira);
      ("miro", Demo.miro);
      ("github", Demo.github);
      ("calendar", Demo.calendar);
      ("sentry", Demo.sentry);
      ("notion", Demo.notion);
    ]
    @ Demo_work.servers @ Demo_ops.servers @ Lsp.servers @ Terminal.servers @ Telemetry_server.servers
  in
  match Array.to_list Sys.argv with
  | [ _; "catalog" ] -> print_string Catalog_json.text
  | [ _; name ] when List.mem_assoc name servers -> Rpc.serve ~name ((List.assoc name servers) ())
  | _ ->
      prerr_endline ("usage: teaide-mcp " ^ String.concat "|" (List.map fst servers));
      exit 2
