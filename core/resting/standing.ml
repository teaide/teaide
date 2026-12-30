open Lwt.Syntax

type t =
  | Idle [@name "idle"]
  | Watched [@name "watched"]
  | Working [@name "working"]
  | Reachable [@name "reachable"]
[@@deriving json, eq] [@@compact_variants]

let path = "/standing"
let patience = Duration.of_seconds 10.

let told ~own (seat : Seat.t) =
  let read () =
    let socket = Stream_socket.opened Unix.PF_INET in
    Lwt.finalize
      (fun () ->
        let* () = Lwt_unix.connect socket (Unix.ADDR_INET (Unix.inet_addr_loopback, seat.port)) in
        let input = Lwt_io.of_fd ~mode:Lwt_io.input ~close:Lwt.return socket and output = Lwt_io.of_fd ~mode:Lwt_io.output ~close:Lwt.return socket in
        let* () = Lwt_io.write output (Printf.sprintf "GET %s?token=%s&own=%d HTTP/1.1\r\nHost: 127.0.0.1:%d\r\n\r\n" path seat.token own seat.port) in
        let* () = Lwt_io.flush output in
        let headers = Re.compile (Re.str "\r\n\r\n") in
        Lwt.map
          (fun text ->
            Option.bind (Re.exec_opt headers text) (fun found ->
                let body = Re.Group.stop found 0 in
                Result.to_option (Derived.parsed of_json (String.sub text body (String.length text - body))))
            |> Option.value ~default:Working
            |> Option.some)
          (Lwt_io.read input))
      (fun () -> Lwt_unix.close socket)
  in
  Duration.timeout patience ~late:None (Lwt.catch read (fun _ -> Lwt.return_none))

let asked ~own seat = Lwt.map (Option.value ~default:Working) (told ~own seat)
