let () =
  let port = ref Release.cloud_port and interface = ref "127.0.0.1" and database = ref "teaide-cloud.sqlite" and idle = ref 60. in
  let config = ref (Sys.getenv_opt "TEAIDE_CLOUD_CONFIG") and base = ref None and local = ref Cloud_wire.Pending.No_local in
  Arg.parse
    [
      ("--port", Arg.Set_int port, Printf.sprintf "PORT  where to listen (%d)" Release.cloud_port);
      ("--interface", Arg.Set_string interface, "ADDRESS  which interface to listen on (127.0.0.1)");
      ("--db", Arg.Set_string database, "FILE  the SQLite database (teaide-cloud.sqlite)");
      ("--idle", Arg.Set_float idle, "SECONDS  drop a /link that has sent nothing for this long (60; a core speaks every 20)");
      ("--config", Arg.String (fun path -> config := Some path), "FILE  the sign-in providers and companies (TEAIDE_CLOUD_CONFIG; docs/cloud.md)");
      ("--base-url", Arg.String (fun url -> base := Some url), "URL  this server's public origin, for the sign-in pages and callbacks (http://ADDRESS:PORT)");
      ("--local-sign-in", Arg.Unit (fun () -> local := Cloud_wire.Pending.Local_offered), " also sign in by name alone, with no proof: for tests and local development only");
    ]
    (fun extra -> raise (Arg.Bad ("unexpected argument " ^ extra)))
    "teaide-cloud [--port PORT] [--interface ADDRESS] [--db FILE] [--idle SECONDS] [--config FILE] [--base-url URL] [--local-sign-in]: the TeaIDE cloud (accounts, their devices, rendezvous, relay)";
  let base = Option.value !base ~default:(Printf.sprintf "http://%s:%d" !interface !port) in
  let configured =
    Option.fold ~none:(Ok (Cloud_server.Config.bare ~base ~local:!local)) ~some:(fun path -> Cloud_server.Config.read ~path ~base ~local:!local) !config
  in
  match (Cloud_server.Store.open_ !database, configured) with
  | _, Error (`Config report) ->
      prerr_endline ("teaide-cloud: cannot read the sign-in config " ^ report);
      exit 1
  | Error (`Store failure), _ ->
      prerr_endline
        ("teaide-cloud: cannot open the database " ^ !database ^ ": "
        ^ match failure with Cloud_server.Store.Unavailable report -> report | Refused problem -> Cloud_wire.Problem.code problem);
      exit 1
  | Ok store, Ok config ->
      let offer = Cloud_server.Config.offer config in
      Printf.printf "teaide-cloud on http://%s:%d, database %s, public at %s\nsign-in: %s%s%s\n%!" !interface !port !database config.base
        (match offer.providers with [] -> "no provider" | providers -> String.concat ", " (List.map Cloud_wire.Provider.label providers))
        (match offer.at_work with Sso_offered -> Printf.sprintf "; SSO for %d domains" (List.length config.companies) | No_sso -> "")
        (match offer.local with Local_offered -> "; the local sign-in by name, with no proof (tests and local development only)" | No_local -> "");
      List.iter (fun signal -> Sys.set_signal signal (Sys.Signal_handle (fun _ -> Unix._exit 0))) [ Sys.sigterm; Sys.sigint ];
      Dream.initialize_log ();
      Logs.set_reporter (Cloud_server.Say.reporter Lwt_unix.stderr ~bound:4096);
      Lwt_main.run
        (Cloud_server.Listen.run ~interface:!interface ~port:!port
           (Dream.logger (Cloud_server.Service.handler store config { rate = 4. *. 1048576.; burst = 16. *. 1048576. } ~idle:!idle)))
