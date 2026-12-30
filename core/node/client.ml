let unreachable report = Fault.json { (Fault.coded Daemon_unreachable) with report = Some report }

let request ~socket ?host request =
  let fd = Stream_socket.opened Unix.PF_UNIX in
  let closing () = Lwt.catch (fun () -> Lwt_unix.close fd) (fun _ -> Lwt.return_unit) in
  Lwt.catch
    (fun () ->
      let open Lwt.Syntax in
      let* () = Lwt_unix.connect fd (Unix.ADDR_UNIX socket) in
      let input = Lwt_io.of_fd ~mode:Lwt_io.input fd and output = Lwt_io.of_fd ~mode:Lwt_io.output fd in
      let envelope = Control.envelope_to_json { id = "1"; host; request } in
      let* () = Lwt_io.write_line output (Yojson.Safe.to_string envelope) in
      let* () = Lwt_io.flush output in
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
      Lwt.finalize answer closing)
    (fun failure ->
      Lwt.bind (closing ()) (fun () ->
          Lwt.return_error (unreachable (match failure with Unix.Unix_error (code, _, _) -> Unix.error_message code | other -> Printexc.to_string other))))

let prompt ~socket asked =
  let patience = Duration.of_seconds 10. in
  Duration.timeout patience ~late:(Error (unreachable ("the daemon is running but gave no answer in " ^ Duration.said patience))) (request ~socket asked)
