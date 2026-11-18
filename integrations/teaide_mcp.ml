let () =
  let root = Sys.getcwd () in
  let serving failure = List.map (fun (name, tools) -> (name, fun () -> Rpc.serve ~name ~failure (tools ()))) in
  let servers =
    serving Rpc.said ([ ("workspace", fun () -> Files.tools root); ("git", fun () -> Git.tools root) ] @ Lsp.servers @ Terminal.servers)
    @ serving Rpc.refused
        ([
           ("slack", Demo.slack);
           ("jira", Demo.jira);
           ("miro", Demo.miro);
           ("github", Demo.github);
           ("calendar", Demo.calendar);
           ("sentry", Demo.sentry);
           ("notion", Demo.notion);
         ]
        @ Demo_work.servers @ Demo_ops.servers)
  in
  match Array.to_list Sys.argv with
  | [ _; "catalog" ] -> print_string Catalog_json.text
  | [ _; name ] when List.mem_assoc name servers -> (List.assoc name servers) ()
  | _ ->
      prerr_endline ("usage: teaide-mcp " ^ String.concat "|" (List.map fst servers));
      exit 2
