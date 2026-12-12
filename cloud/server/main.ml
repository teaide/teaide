let () =
  let port = ref 8790 and interface = ref "127.0.0.1" and database = ref "teaide-cloud.sqlite" in
  Arg.parse
    [
      ("--port", Arg.Set_int port, "PORT  where to listen (8790)");
      ("--interface", Arg.Set_string interface, "ADDRESS  which interface to listen on (127.0.0.1)");
      ("--db", Arg.Set_string database, "FILE  the SQLite database (teaide-cloud.sqlite)");
    ]
    (fun extra -> raise (Arg.Bad ("unexpected argument " ^ extra)))
    "teaide-cloud [--port PORT] [--interface ADDRESS] [--db FILE]: the TeaIDE cloud v0 (one account, its devices, rendezvous, relay)";
  match Cloud_server.Store.open_ !database with
  | Error (`Store failure) ->
      prerr_endline
        ("teaide-cloud: cannot open the database " ^ !database ^ ": "
        ^ match failure with Cloud_server.Store.Unavailable report -> report | Refused problem -> Cloud_wire.Problem.code problem);
      exit 1
  | Ok store ->
      Printf.printf "teaide-cloud v0 on http://%s:%d, database %s\npseudo sign-in for local testing: one account, signed in by name alone\n%!" !interface !port
        !database;
      Dream.run ~interface:!interface ~port:!port ~greeting:false
        (Dream.logger (Cloud_server.Service.handler store { rate = 4. *. 1048576.; burst = 16. *. 1048576. }))
