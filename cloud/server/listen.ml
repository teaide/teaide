(** Gluten's socket I/O for one connection; a failed write closes the socket and fails, so no writer retries it. *)
module Io = struct
  type socket = Lwt_unix.file_descr
  type addr = Unix.sockaddr

  let close socket =
    match Lwt_unix.state socket with
    | Closed -> Lwt.return_unit
    | Opened | Aborted _ ->
        Lwt.catch
          (fun () ->
            Lwt_unix.shutdown socket SHUTDOWN_ALL;
            Lwt_unix.close socket)
          (fun _ -> Lwt.return_unit)

  let read socket buffer ~off ~len =
    Lwt.catch
      (fun () -> Lwt.bind (Lwt_bytes.read socket buffer off len) (function 0 -> Lwt.fail End_of_file | read -> Lwt.return read))
      (function
        | End_of_file | Unix.Unix_error (EBADF, _, _) -> Lwt.fail End_of_file
        | failure -> Lwt.bind (close socket) (fun () -> Lwt.fail failure))

  let writev socket iovecs =
    Lwt.catch
      (fun () ->
        Lwt.bind (Faraday_lwt_unix.writev_of_fd socket iovecs) (function `Ok _ as wrote -> Lwt.return wrote | `Closed -> Lwt.fail End_of_file))
      (fun failure -> Lwt.bind (close socket) (fun () -> Lwt.fail failure))

  let shutdown_receive socket =
    match Lwt_unix.state socket with
    | Closed -> ()
    | Opened | Aborted _ -> ( try Lwt_unix.shutdown socket SHUTDOWN_RECEIVE with Unix.Unix_error _ -> ())
end

module Server = Httpun_lwt.Server (Gluten_lwt.Server (Io))

let run ~interface ~port handler =
  let open Lwt.Syntax in
  Sys.set_signal Sys.sigpipe Sys.Signal_ignore;
  let errors = Dream__http.Error_handler.default in
  let request_handler = Dream__http.Http.wrap_handler false errors (Dream__http.Http.built_in_middleware errors handler) in
  let* addresses = Lwt_unix.getaddrinfo interface (string_of_int port) [] in
  match addresses with
  | [] -> Lwt.fail_with ("no interface with address " ^ interface)
  | address :: _ ->
      let* _ =
        Lwt_io.establish_server_with_client_socket address.ai_addr (fun client socket ->
            Lwt.catch
              (fun () -> Server.create_connection_handler ~request_handler:(request_handler socket) ~error_handler:(Dream__http.Error_handler.httpaf errors) client socket)
              (fun _ -> Io.close socket))
      in
      fst (Lwt.wait ())
