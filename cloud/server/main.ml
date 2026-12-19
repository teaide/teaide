let () =
  let port = ref Release.cloud_port and interface = ref "127.0.0.1" and database = ref "teaide-cloud.sqlite" and idle = ref 60. in
  let config = ref (Sys.getenv_opt "TEAIDE_CLOUD_CONFIG") and base = ref None and local = ref Cloud_wire.Pending.No_local in
  let app = ref None in
  let telemetry = ref (Option.bind (Sys.getenv_opt "TEAIDE_CLOUD_TELEMETRY") (function "" -> None | path -> Some path)) in
  Arg.parse
    [
      ("--port", Arg.Set_int port, Printf.sprintf "PORT  where to listen (%d)" Release.cloud_port);
      ("--interface", Arg.Set_string interface, "ADDRESS  which interface to listen on (127.0.0.1)");
      ("--db", Arg.Set_string database, "FILE  the SQLite database (teaide-cloud.sqlite)");
      ("--idle", Arg.Set_float idle, "SECONDS  drop a /link that has sent nothing for this long (60; a core speaks every 20)");
      ("--config", Arg.String (fun path -> config := Some path), "FILE  the sign-in providers and companies (TEAIDE_CLOUD_CONFIG; docs/cloud.md)");
      ("--base-url", Arg.String (fun url -> base := Some url), "URL  this server's public origin, for the sign-in pages and callbacks (http://ADDRESS:PORT)");
      ( "--telemetry",
        Arg.String (fun path -> telemetry := Some path),
        "FILE  OTEL_* settings, one NAME=value a line, for those the environment does not set (TEAIDE_CLOUD_TELEMETRY; docs/observability.md)" );
      ("--app-origin", Arg.String (fun url -> app := Some url), "URL  the phone app's origin (https://app.teaide.dev): CORS answers it alone, and a sign-in it starts returns to it");
      ("--local-sign-in", Arg.Unit (fun () -> local := Cloud_wire.Pending.Local_offered), " also sign in by name alone, with no proof: for tests and local development only");
    ]
    (fun extra -> raise (Arg.Bad ("unexpected argument " ^ extra)))
    "teaide-cloud [--port PORT] [--interface ADDRESS] [--db FILE] [--idle SECONDS] [--config FILE] [--base-url URL] [--app-origin URL] [--telemetry FILE] [--local-sign-in]: the TeaIDE cloud (accounts, their devices, rendezvous, relay)";
  let base = Option.value !base ~default:(Printf.sprintf "http://%s:%d" !interface !port) in
  let configured =
    Result.bind
      (Option.fold ~none:(Ok (Cloud_server.Config.bare ~base ~local:!local)) ~some:(fun path -> Cloud_server.Config.read ~path ~base ~local:!local) !config)
      (fun config ->
        Option.fold !app ~none:(Ok config) ~some:(fun given ->
            Option.fold (Cloud_wire.Origin.of_string given) ~none:(Error (`Config ("--app-origin " ^ given ^ " is not an origin"))) ~some:(fun origin -> Ok (Cloud_server.Config.serving config origin))))
  in
  let settings = Option.fold ~none:(Ok None) ~some:(fun path -> Result.map Option.some (Telemetry.Server.Settings.read path)) !telemetry in
  match (Cloud_server.Store.open_ !database, configured, settings) with
  | _, _, Error (`Settings failure) ->
      prerr_endline
        ("teaide-cloud: cannot read the telemetry settings " ^ Option.value ~default:"" !telemetry ^ ": "
        ^
        match failure with
        | Telemetry.Server.Settings.Unreadable report -> report
        | Not_a_setting line -> Printf.sprintf "line %d is not a comment or OTEL_NAME=value" line);
      exit 1
  | _, Error (`Config report), _ ->
      prerr_endline ("teaide-cloud: cannot read the sign-in config " ^ report);
      exit 1
  | Error (`Store failure), _, _ ->
      prerr_endline
        ("teaide-cloud: cannot open the database " ^ !database ^ ": "
        ^ match failure with Cloud_server.Store.Unavailable report -> report | Refused problem -> Cloud_wire.Problem.code problem);
      exit 1
  | Ok store, Ok config, Ok settings ->
      let offer = Cloud_server.Config.offer config in
      let exported =
        match Telemetry.Server.start ~name:"teaide-cloud" ?settings () with
        | Ok Otlp -> "telemetry over OTLP"
        | Ok Off -> "no telemetry (OTEL_EXPORTER_OTLP_ENDPOINT is not set)"
        | Error (`Server Recording) -> "telemetry already recording"
      in
      Printf.printf "teaide-cloud on http://%s:%d, database %s, public at %s, %s\nsign-in: %s%s%s\n%!" !interface !port !database config.base exported
        (match offer.providers with [] -> "no provider" | providers -> String.concat ", " (List.map Cloud_wire.Provider.label providers))
        (match offer.at_work with Sso_offered -> Printf.sprintf "; SSO for %d domains" (List.length config.companies) | No_sso -> "")
        (match offer.local with Local_offered -> "; the local sign-in by name, with no proof (tests and local development only)" | No_local -> "");
      List.iter (fun signal -> Sys.set_signal signal (Sys.Signal_handle
             (fun _ ->
               Telemetry.stop ();
               Unix._exit 0))) [ Sys.sigterm; Sys.sigint ];
      Dream.initialize_log ();
      Logs.set_reporter (Cloud_server.Say.reporter Lwt_unix.stderr ~bound:4096);
      Lwt_main.run
        (Cloud_server.Listen.run ~interface:!interface ~port:!port
           (Dream.logger (Cloud_server.Service.handler store config Cloud_server.Service.launch ~idle:!idle)))
