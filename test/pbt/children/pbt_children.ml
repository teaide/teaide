(* Programs the core starts are collected however the signal of their end fares: it comes, is blocked, or its handler is
   gone. Every run answers, and no ended program stays behind. *)
open QCheck2

(** What becomes of the signal that a program ended. *)
type signal = Comes | Blocked | Unhandled

let () =
  Pbt.run
    [
      Test.make ~name:"every program that ended is collected, with or without the system's signal" ~count:(Pbt.count 6)
        ~print:(fun (_, runs) -> string_of_int runs)
        Gen.(pair (oneof_list [ Comes; Blocked; Unhandled ]) (int_range 1 20))
        (fun (signal, runs) ->
          let run () = Git_program.run [ "--version" ] in
          ignore (Lwt_main.run (run ()));
          (match signal with
          | Comes -> ()
          | Blocked -> ignore (Thread.sigmask SIG_BLOCK [ Sys.sigchld ])
          | Unhandled -> Sys.set_signal Sys.sigchld Signal_default);
          let answered =
            Lwt_main.run
              (Duration.timeout (Duration.of_seconds 10.) ~late:[]
                 (Lwt.pick [ Lwt_list.map_p (fun _ -> run ()) (List.init runs Fun.id); Children.collected () ]))
          in
          let left = match Unix.waitpid [ WNOHANG ] (-1) with _ -> `Some | exception Unix.Unix_error (ECHILD, _, _) -> `None in
          ignore (Thread.sigmask SIG_UNBLOCK [ Sys.sigchld ]);
          Lwt_unix.reinstall_signal_handler Sys.sigchld;
          (List.length answered = runs || Test.fail_reportf "%d of %d answered" (List.length answered) runs)
          && (left = `None || Test.fail_report "an ended program stays behind"));
    ]
