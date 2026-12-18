let () =
  let port = ref Release.cloud_port and interface = ref "127.0.0.1" and database = ref "teaide-cloud.sqlite" and idle = ref 60. in
  Arg.parse
    [
      ("--port", Arg.Set_int port, Printf.sprintf "PORT  where to listen (%d)" Release.cloud_port);
      ("--interface", Arg.Set_string interface, "ADDRESS  which interface to listen on (127.0.0.1)");
      ("--db", Arg.Set_string database, "FILE  the SQLite database (teaide-cloud.sqlite)");
      ("--idle", Arg.Set_float idle, "SECONDS  drop a /link that has sent nothing for this long (60; a core speaks every 20)");
    ]
    (fun extra -> raise (Arg.Bad ("unexpected argument " ^ extra)))
    "teaide-cloud [--port PORT] [--interface ADDRESS] [--db FILE] [--idle SECONDS]: the TeaIDE cloud v0 (one account, its devices, rendezvous, relay)";
  match Cloud_server.Store.open_ !database with
  | Error (`Store failure) ->
      prerr_endline
        ("teaide-cloud: cannot open the database " ^ !database ^ ": "
        ^ match failure with Cloud_server.Store.Unavailable report -> report | Refused problem -> Cloud_wire.Problem.code problem);
      exit 1
  | Ok store ->
      Printf.printf "teaide-cloud v0 on http://%s:%d, database %s\npseudo sign-in for local testing: one account, signed in by name alone\n%!" !interface !port
        !database;
      List.iter (fun signal -> Sys.set_signal signal (Sys.Signal_handle (fun _ -> Unix._exit 0))) [ Sys.sigterm; Sys.sigint ];
      Dream.initialize_log ();
      Logs.set_reporter (Cloud_server.Say.reporter Lwt_unix.stderr ~bound:4096);
      Lwt_main.run
        (Cloud_server.Listen.run ~interface:!interface ~port:!port
           (Dream.logger (Cloud_server.Service.handler store { rate = 4. *. 1048576.; burst = 16. *. 1048576. } ~idle:!idle)))
