let unreachable report = Fault.json { (Fault.coded "daemon_unreachable") with report = Some report }

let request ~socket ?host request =
  let fd = Lwt_unix.socket Unix.PF_UNIX Unix.SOCK_STREAM 0 in
  let closing () = Lwt.catch (fun () -> Lwt_unix.close fd) (fun _ -> Lwt.return_unit) in
  Lwt.catch
    (fun () ->
      Lwt.bind (Lwt_unix.connect fd (Unix.ADDR_UNIX socket)) (fun () ->
          let input = Lwt_io.of_fd ~mode:Lwt_io.input fd and output = Lwt_io.of_fd ~mode:Lwt_io.output fd in
          let envelope = Control.envelope_to_json { id = "1"; host; request } in
          Lwt.bind (Lwt_io.write_line output (Yojson.Safe.to_string envelope)) (fun () ->
              Lwt.bind (Lwt_io.flush output) (fun () ->
                  let rec answer () =
                    Lwt.bind (Lwt_io.read_line_opt input) (function
                      | None -> Lwt.return_error (unreachable "the daemon closed the connection")
                      | Some line -> (
                          match
                            Result.bind
                              (try Ok (Yojson.Safe.from_string line) with Yojson.Json_error report -> Error (`Control (Control.Malformed report)))
                              Control.answer_of_json
                          with
                          | Ok { answered = "1"; outcome } -> Lwt.return outcome
                          | Ok _ | Error (`Control _) -> answer ()))
                  in
                  Lwt.finalize answer closing))))
    (fun failure ->
      Lwt.bind (closing ()) (fun () ->
          Lwt.return_error (unreachable (match failure with Unix.Unix_error (code, _, _) -> Unix.error_message code | other -> Printexc.to_string other))))
