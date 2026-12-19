type t = { port : int; stop : unit -> unit Lwt.t }
type refusal = Foreign_origin of string

let rewrite ~local ~remote head =
  let lines = String.split_on_char '\n' head in
  let origin line =
    match String.index_opt line ':' with
    | Some at when String.lowercase_ascii (String.trim (String.sub line 0 at)) = "origin" ->
        Some (String.trim (String.sub line (at + 1) (String.length line - at - 1)))
    | _ -> None
  in
  match List.find_map origin lines with
  | None -> Ok head
  | Some sent when sent = local ->
      Ok (String.concat "\n" (List.map (fun line -> Option.fold ~none:line ~some:(fun _ -> "Origin: " ^ remote ^ "\r") (origin line)) lines))
  | Some sent -> Error (`Proxy (Foreign_origin sent))

let start ~upstream ~remote =
  let listener = Lwt_unix.socket Unix.PF_INET Unix.SOCK_STREAM 0 in
  Lwt_unix.setsockopt listener Unix.SO_REUSEADDR true;
  Lwt.bind (Lwt_unix.bind listener (Unix.ADDR_INET (Unix.inet_addr_loopback, 0))) (fun () ->
      Lwt_unix.listen listener 64;
      let port = match Lwt_unix.getsockname listener with Unix.ADDR_INET (_, port) -> port | Unix.ADDR_UNIX _ -> 0 in
      let local = Printf.sprintf "http://127.0.0.1:%d" port in
      let quietly f = Lwt.catch f (fun _ -> Lwt.return_unit) in
      let rec pump from into buffer =
        Lwt.bind (Lwt_unix.read from buffer 0 (Bytes.length buffer)) (function
          | 0 -> quietly (fun () -> Lwt.return (Lwt_unix.shutdown into Unix.SHUTDOWN_SEND))
          | count ->
              let rec all offset = if offset = count then Lwt.return_unit else Lwt.bind (Lwt_unix.write into buffer offset (count - offset)) (fun sent -> all (offset + sent)) in
              Lwt.bind (all 0) (fun () -> pump from into buffer))
      in
      let head client =
        let buffer = Bytes.create 65536 in
        let rec more filled =
          let text = Bytes.sub_string buffer 0 filled in
          match Re.exec_opt (Re.compile (Re.str "\r\n\r\n")) text with
          | Some found -> Lwt.return_some (text, Re.Group.stop found 0)
          | None when filled = Bytes.length buffer -> Lwt.return_none
          | None -> Lwt.bind (Lwt_unix.read client buffer filled (Bytes.length buffer - filled)) (function 0 -> Lwt.return_none | count -> more (filled + count))
        in
        more 0
      in
      let refuse client status =
        let answer = Printf.sprintf "HTTP/1.1 %s\r\nContent-Length: 0\r\nConnection: close\r\n\r\n" (Status.line status) in
        quietly (fun () -> Lwt.map ignore (Lwt_unix.write_string client answer 0 (String.length answer)))
      in
      let serve client =
        Lwt.finalize
          (fun () ->
            Lwt.bind (head client) (function
              | None -> refuse client Status.Bad_request
              | Some (text, stop) -> (
                  match rewrite ~local ~remote:(remote ()) (String.sub text 0 stop) with
                  | Error (`Proxy (Foreign_origin _)) -> refuse client Status.Forbidden
                  | Ok rewritten ->
                      Lwt.bind (upstream ()) (function
                        | Error _ -> refuse client Status.Bad_gateway
                        | Ok server ->
                            Lwt.finalize
                              (fun () ->
                                let first = rewritten ^ String.sub text stop (String.length text - stop) in
                                Lwt.bind (Lwt_unix.write_string server first 0 (String.length first)) (fun _ ->
                                    Lwt.join [ quietly (fun () -> pump client server (Bytes.create 65536)); quietly (fun () -> pump server client (Bytes.create 65536)) ]))
                              (fun () -> quietly (fun () -> Lwt_unix.close server))))))
          (fun () -> quietly (fun () -> Lwt_unix.close client))
      in
      let accepting =
        let rec accept () =
          Lwt.bind (Lwt_unix.accept listener) (fun (client, _) ->
              (try Lwt_unix.setsockopt client Unix.TCP_NODELAY true with Unix.Unix_error _ -> ());
              Lwt.async (fun () -> quietly (fun () -> serve client));
              accept ())
        in
        Lwt.catch accept (fun _ -> Lwt.return_unit)
      in
      Lwt.return
        {
          port;
          stop =
            (fun () ->
              Lwt.cancel accepting;
              quietly (fun () -> Lwt_unix.close listener));
        })
