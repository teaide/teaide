open Lwt.Syntax

type error = Unreachable of string | Untrusted of string
type t = { input : Lwt_io.input_channel; output : Lwt_io.output_channel; finish : unit -> unit Lwt.t }

(** A TLS connection libcurl holds. *)
type tls

(** What one non-blocking move of bytes did; only the C stubs build it. *)
type progress = Blocked | Moved of int | Broken of string [@@warning "-37"]

external tls_open : string -> int -> string option -> (tls, error) result = "teaide_tls_open"
external tls_socket : tls -> Unix.file_descr = "teaide_tls_socket"
external tls_receive : tls -> Lwt_bytes.t -> int -> int -> progress = "teaide_tls_receive"
external tls_send : tls -> Lwt_bytes.t -> int -> int -> progress = "teaide_tls_send"
external tls_close : tls -> unit = "teaide_tls_close"

let tcp ~host ~port =
  Lwt.catch
    (fun () ->
      let* addresses = Lwt_unix.getaddrinfo host (string_of_int port) [ Unix.AI_SOCKTYPE Unix.SOCK_STREAM ] in
      match addresses with
      | [] -> Lwt.return_error (`Line (Unreachable ("no address for " ^ host)))
      | address :: _ ->
          let socket = Lwt_unix.socket address.ai_family Unix.SOCK_STREAM 0 in
          Lwt.catch
            (fun () ->
              let* () = Lwt_unix.connect socket address.ai_addr in
              (try Lwt_unix.setsockopt socket Unix.TCP_NODELAY true with Unix.Unix_error _ -> ());
              Lwt.return_ok socket)
            (fun failure ->
              let* () = Lwt.catch (fun () -> Lwt_unix.close socket) (fun _ -> Lwt.return_unit) in
              Lwt.fail failure))
    (function
      | Unix.Unix_error (code, _, _) -> Lwt.return_error (`Line (Unreachable (Unix.error_message code)))
      | failure -> Lwt.return_error (`Line (Unreachable (Printexc.to_string failure))))

let open_ (origin : Cloud_wire.Origin.t) =
  match origin with
  | Plain { host; port } ->
      Lwt_result.map
        (fun socket ->
          {
            input = Lwt_io.of_fd ~mode:Lwt_io.input socket;
            output = Lwt_io.of_fd ~mode:Lwt_io.output socket;
            finish = (fun () -> Lwt.catch (fun () -> Lwt_unix.close socket) (fun _ -> Lwt.return_unit));
          })
        (tcp ~host ~port)
  | Secure { host; port; place } -> (
      let anchor = match place with Loopback -> Option.bind (Sys.getenv_opt "TEAIDE_CLOUD_CA") (function "" -> None | file -> Some file) | Local_network | Internet -> None in
      let+ opened = Lwt.catch (fun () -> Lwt_preemptive.detach (fun () -> tls_open host port anchor) ()) (fun failure -> Lwt.return_error (Unreachable (Printexc.to_string failure))) in
      match opened with
      | Error error -> Error (`Line error)
      | Ok tls ->
          let socket = Lwt_unix.of_unix_file_descr ~blocking:false ~set_flags:false (tls_socket tls) in
          let rec move step wait buffer offset length =
            match step tls buffer offset length with
            | Moved count -> Lwt.return count
            | Blocked ->
                let* () = wait socket in
                move step wait buffer offset length
            | Broken report -> Lwt.fail (Unix.Unix_error (Unix.ECONNRESET, "tls", report))
          in
          Ok
            {
              input = Lwt_io.make ~mode:Lwt_io.input (move tls_receive Lwt_unix.wait_read);
              output = Lwt_io.make ~mode:Lwt_io.output (move tls_send Lwt_unix.wait_write);
              finish =
                (fun () ->
                  Lwt_unix.abort socket (Unix.Unix_error (Unix.ECONNABORTED, "tls", "closed"));
                  Lwt.return (tls_close tls));
            })

let traceparent () = Option.fold ~none:[] ~some:(fun context -> [ "traceparent: " ^ Telemetry.Context.traceparent context ]) (Telemetry.Context.recorded ())
let input t = t.input
let output t = t.output
let close t = t.finish ()
let describe = function Unreachable report -> report | Untrusted report -> "the server's certificate is not trusted: " ^ report
