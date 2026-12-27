let rec collected () =
  Lwt.bind (Duration.sleep (Duration.of_seconds 1.)) (fun () ->
      if Lwt_unix.wait_count () > 0 then Lwt_unix.handle_signal Sys.sigchld;
      collected ())

let within ?limit ?cwd ?env command work =
  let process = Lwt_process.open_process_full ?cwd ?env command in
  let quietly run = Lwt.catch (fun () -> Lwt.map ignore (run ())) (fun _ -> Lwt.return_unit) in
  let rec over until =
    match process#state with
    | Lwt_process.Exited _ -> Lwt.return_unit
    | Running when Unix.gettimeofday () > until -> Lwt.return (process#terminate)
    | Running -> Lwt.bind (Duration.sleep (Duration.of_ms 10)) (fun () -> over until)
  in
  let stopped () =
    process#kill Sys.sigterm;
    quietly (fun () -> over (Unix.gettimeofday () +. 1.))
  in
  let overdue =
    Option.fold ~none:(fst (Lwt.task ()))
      ~some:(fun limit ->
        Lwt.bind (Duration.sleep limit) (fun () ->
            Lwt.bind (stopped ()) (fun () -> Lwt.bind (Duration.sleep (Duration.of_seconds 1.)) (fun () -> Lwt.fail_with "it did not end in time"))))
      limit
  in
  Lwt.catch
    (fun () -> Lwt.bind (Lwt.pick [ work process; overdue ]) (fun answer -> Lwt.map (fun _ -> answer) process#close))
    (fun problem ->
      Lwt.bind
        (Lwt.no_cancel (Lwt.bind (stopped ()) (fun () -> quietly (fun () -> process#close))))
        (fun () -> Lwt.fail problem))
