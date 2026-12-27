let rec collected () =
  Lwt.bind (Duration.sleep (Duration.of_seconds 1.)) (fun () ->
      if Lwt_unix.wait_count () > 0 then Lwt_unix.handle_signal Sys.sigchld;
      collected ())

let within ?cwd ?env command work =
  let process = Lwt_process.open_process_full ?cwd ?env command in
  let quietly run = Lwt.catch (fun () -> Lwt.map ignore (run ())) (fun _ -> Lwt.return_unit) in
  let rec over until =
    match process#state with
    | Lwt_process.Exited _ -> Lwt.return_unit
    | Running when Unix.gettimeofday () > until -> Lwt.return (process#terminate)
    | Running -> Lwt.bind (Duration.sleep (Duration.of_ms 10)) (fun () -> over until)
  in
  Lwt.catch
    (fun () -> Lwt.bind (Lwt.pick [ work process; fst (Lwt.task ()) ]) (fun answer -> Lwt.map (fun _ -> answer) process#close))
    (fun problem ->
      process#kill Sys.sigterm;
      Lwt.bind
        (Lwt.no_cancel (Lwt.bind (quietly (fun () -> over (Unix.gettimeofday () +. 1.))) (fun () -> quietly (fun () -> process#close))))
        (fun () -> Lwt.fail problem))
