let rec collected () =
  Lwt.bind (Duration.sleep (Duration.of_seconds 1.)) (fun () ->
      if Lwt_unix.wait_count () > 0 then Lwt_unix.handle_signal Sys.sigchld;
      collected ())
