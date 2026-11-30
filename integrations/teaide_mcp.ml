let () =
  let worlds = [ ("kaiten", Kaiten.world); ("taxonomy", Taxonomy.world); ("dream", Dream.world) ] in
  let named = Option.value ~default:"kaiten" (Sys.getenv_opt "TEAIDE_DEMO_WORLD") in
  match (Array.to_list Sys.argv, List.assoc_opt named worlds) with
  | [ _; "catalog" ], _ -> print_string Catalog_json.text
  | _, None ->
      prerr_endline ("unknown TEAIDE_DEMO_WORLD " ^ named ^ ", expected " ^ String.concat "|" (List.map fst worlds));
      exit 2
  | arguments, Some world -> (
      let root = Sys.getcwd () in
      let servers =
        List.map
          (fun (name, tools) -> (name, (Rpc.Sequential, tools)))
          ([ ("workspace", fun () -> Files.tools root); ("git", fun () -> Git.tools root) ]
          @ Demo.servers world @ Demo_comms.servers world @ Demo_github.servers ~root world @ Demo_jira.servers world @ Demo_linear.servers world @ Demo_confluence.servers world
          @ Demo_gitlab.servers world @ Demo_work.servers world @ Demo_ops.servers world @ Tests.servers @ Debug.servers @ Telemetry_server.servers @ Ocaml.servers @ Http.servers)
        @ List.map (fun (name, tools) -> (name, (Rpc.Concurrent, tools))) (Lsp.servers @ Terminal.servers)
      in
      match arguments with
      | [ _; "slack"; "--live" ] ->
          Result.fold
            ~error:(fun reason ->
              prerr_endline reason;
              exit 2)
            ~ok:(fun token -> Rpc.serve ~name:"slack" ~calls:Rpc.Sequential ~answers:[] (Slack_web.tools (Slack_web.curl token)))
            (Slack_web.token
               (match Sys.getenv_opt "SLACK_BOT_TOKEN" with
               | Some "" | None -> (
                   match
                     Unix.open_process_args_in "/usr/bin/security"
                       [| "/usr/bin/security"; "find-generic-password"; "-s"; "TeaIDE"; "-a"; "secret:SLACK_BOT_TOKEN"; "-w" |]
                   with
                   | exception Unix.Unix_error _ -> None
                   | channel ->
                       let line = try Some (String.trim (input_line channel)) with End_of_file -> None in
                       ignore (Unix.close_process_in channel);
                       line)
               | found -> found))
      | [ _; name ] when List.mem_assoc name servers ->
          if List.mem name [ "lsp"; "terminal"; "tests"; "debug"; "ocaml" ] then
            Result.iter Toolchain.apply (Toolchain.detect root);
          let calls, tools = List.assoc name servers in
          let answers = [ ("workspace", Files.answers); ("git", Git.answers); ("terminal", Terminal.answers) ] in
          Rpc.serve ~name ~calls ~answers:(Option.value ~default:[] (List.assoc_opt name answers)) (tools ())
      | _ ->
          prerr_endline ("usage: teaide-mcp catalog|slack --live|" ^ String.concat "|" (List.map fst servers));
          exit 2)
