let held () =
  let parent = Unix.getppid () and every = Duration.of_seconds 1. and grace = Duration.of_seconds 5. in
  let rec watched () =
    Thread.delay (Duration.to_seconds every);
    match Unix.getppid () with
    | now when now = parent -> watched ()
    | _ ->
        ignore
          (Thread.create
             (fun () ->
               Thread.delay (Duration.to_seconds grace);
               Unix._exit 0)
             ());
        exit 0
  in
  ignore (Thread.create watched ())
