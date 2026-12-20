let () =
  let worlds = [ ("kaiten", Kaiten.world); ("taxonomy", Taxonomy.world); ("dream", Dream.world) ] in
  let named = Option.value ~default:"kaiten" (Sys.getenv_opt "TEAIDE_DEMO_WORLD") in
  match (Array.to_list Sys.argv, List.assoc_opt named worlds) with
  | [ _; "catalog" ], _ -> print_string Catalog_json.text
  | [ _; "chat"; socket ], _ -> (
      let connection = Unix.socket PF_UNIX SOCK_STREAM 0 in
      match Unix.connect connection (ADDR_UNIX socket) with
      | exception Unix.Unix_error (error, _, _) ->
          prerr_endline ("teaide-mcp chat: TeaIDE's turn is not listening at " ^ socket ^ ": " ^ Unix.error_message error);
          exit 2
      | () ->
          Lifeline.held ();
          let into = Unix.out_channel_of_descr connection and back = Unix.in_channel_of_descr connection in
          let carried source sink =
            let rec next () =
              match In_channel.input_line source with
              | None -> ()
              | Some line ->
                  output_string sink (line ^ "\n");
                  flush sink;
                  next ()
            in
            try next () with Sys_error _ -> ()
          in
          ignore
            (Thread.create
               (fun () ->
                 carried stdin into;
                 try Unix.shutdown connection SHUTDOWN_SEND with Unix.Unix_error _ -> ())
               ());
          carried back stdout)
  | _, None ->
      prerr_endline ("unknown TEAIDE_DEMO_WORLD " ^ named ^ ", expected " ^ String.concat "|" (List.map fst worlds));
      exit 2
  | arguments, Some world -> (
      let root = Sys.getcwd () in
      let by_fields answers = List.map (fun (tool : By_fields.t) -> By_fields.tool ?answer:(List.assoc_opt tool.name answers) tool) in
      let before answers = List.map (fun (name, tools) -> (name, fun () -> by_fields answers (tools ()))) in
      let servers =
        List.map
          (fun (name, tools) -> (name, (Rpc.Sequential, tools)))
          ([ ("workspace", fun () -> Files.tools root); ("git", fun () -> Git.tools root) ]
          @ before Slack_web.answers
              (Demo.servers world @ Demo_comms.servers world @ Demo_jira.servers world
             @ Demo_gitlab.servers world @ Demo_work.servers world)
          @ Demo_github.servers ~root world @ Demo_ops.servers world @ Demo_linear.servers world @ Demo_confluence.servers world @ Demo_posthog.servers world @ Demo_datadog.servers world @ Demo_launchdarkly.servers world @ Telemetry_server.servers @ Debug.servers @ Tests.servers @ Ocaml.servers @ Http.servers)
        @ List.map (fun (name, tools) -> (name, (Rpc.Concurrent, tools))) (Lsp.servers @ Terminal.servers)
      in
      match arguments with
      | [ _; "slack"; "--live" ] ->
          Result.fold
            ~error:(fun reason ->
              prerr_endline reason;
              exit 2)
            ~ok:(fun token -> Rpc.serve ~name:"slack" ~calls:Rpc.Sequential (by_fields Slack_web.answers (Slack_web.tools (Slack_web.curl token))))
            (Slack_web.token (Sys.getenv_opt "SLACK_BOT_TOKEN"))
      | [ _; name ] when List.mem_assoc name servers ->
          if List.mem name [ "lsp"; "terminal"; "tests"; "debug"; "ocaml" ] then
            Result.iter Toolchain.apply (Toolchain.detect root);
          let calls, tools = List.assoc name servers in
          Rpc.serve ~name ~calls (tools ())
      | _ ->
          prerr_endline ("usage: teaide-mcp catalog|slack --live|" ^ String.concat "|" (List.map fst servers));
          exit 2)
