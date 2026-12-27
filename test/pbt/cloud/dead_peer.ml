let connect socket port =
  let before = Unix.sigprocmask SIG_BLOCK [ Sys.sigchld ] in
  Fun.protect ~finally:(fun () -> ignore (Unix.sigprocmask SIG_SETMASK before)) (fun () -> Unix.connect socket (ADDR_INET (Unix.inet_addr_loopback, port)))

let () =
  let server = Sys.argv.(1) in
  let port =
    let socket = Unix.socket PF_INET SOCK_STREAM 0 in
    Unix.bind socket (ADDR_INET (Unix.inet_addr_loopback, 0));
    let port = match Unix.getsockname socket with ADDR_INET (_, port) -> port | ADDR_UNIX _ -> 0 in
    Unix.close socket;
    port
  in
  let database = Filename.temp_file "teaide-cloud-dead-peer" ".sqlite" in
  let quiet = Unix.openfile "/dev/null" [ O_WRONLY ] 0 in
  let pid = Unix.create_process server [| server; "--port"; string_of_int port; "--db"; database; "--idle"; "1"; "--local-sign-in" |] Unix.stdin quiet quiet in
  let finish code =
    Unix.kill pid Sys.sigkill;
    let rec reaped () = match Unix.waitpid [] pid with _ -> () | exception Unix.Unix_error (EINTR, _, _) -> reaped () in
    reaped ();
    exit code
  in
  let failed report =
    print_endline report;
    finish 1
  in
  let devices () =
    match
      let socket = Unix.socket PF_INET SOCK_STREAM 0 in
      Fun.protect
        ~finally:(fun () -> Unix.close socket)
        (fun () ->
          Unix.setsockopt_float socket SO_RCVTIMEO 1.;
          Unix.setsockopt_float socket SO_SNDTIMEO 1.;
          connect socket port;
          let request = Bytes.of_string "GET /devices HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n" in
          ignore (Unix.write socket request 0 (Bytes.length request));
          let answer = Bytes.create 64 in
          let read = Unix.read socket answer 0 64 in
          Bytes.sub_string answer 0 read)
    with
    | answer when String.starts_with ~prefix:"HTTP/1.1 401" answer -> Ok ()
    | answer -> Error ("answered " ^ String.escaped answer)
    | exception Unix.Unix_error (code, _, _) -> Error (Unix.error_message code)
  in
  let started = Instant.now () and patience = Duration.of_seconds 120. in
  let rec ready () =
    match (devices (), Unix.waitpid [ WNOHANG ] pid) with
    | Ok (), _ -> ()
    | Error report, (exited, _) when exited = pid ->
        print_endline ("the server exited before it answered: " ^ report);
        exit 1
    | Error report, _ when Duration.compare (Instant.since started (Instant.now ())) patience > 0 -> failed ("the server never started: " ^ report)
    | Error _, _ ->
        Unix.sleepf 0.05;
        ready ()
  in
  ready ();
  let origin = Option.get (Cloud_wire.Origin.of_string (Printf.sprintf "http://127.0.0.1:%d" port)) in
  let folder = Filename.temp_file "teaide-cloud-dead-peer" "" in
  Sys.remove folder;
  Sys.mkdir folder 0o700;
  let credentials, authorization =
    Lwt_main.run
      (let open Lwt.Syntax in
       let* login = Cloud.Client.login ~config:folder ~server:origin ~name:(Option.get (Cloud_wire.Name.of_string "Gleb")) ~device:(Option.get (Cloud_wire.Name.of_string "Phone")) in
       let credentials = (Result.get_ok login).credentials in
       let+ session = Cloud.Client.session credentials in
       (credentials, Cloud_wire.Session.authorization (Result.get_ok session).session))
  in
  let link () =
    let socket = Unix.socket PF_INET SOCK_STREAM 0 in
    Unix.setsockopt_int socket SO_RCVBUF 4096;
    Unix.setsockopt_float socket SO_RCVTIMEO 3.;
    connect socket port;
    let request =
      Printf.sprintf
        "GET /link HTTP/1.1\r\nHost: 127.0.0.1:%d\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\nAuthorization: %s\r\n\r\n"
        port authorization
    in
    ignore (Unix.write_substring socket request 0 (String.length request));
    let rec head seen =
      match String.ends_with ~suffix:"\r\n\r\n" seen with
      | true -> seen
      | false ->
          let byte = Bytes.create 1 in
          (match Unix.read socket byte 0 1 with 0 -> failed ("the link closed during its handshake: " ^ seen) | _ -> ());
          head (seen ^ Bytes.to_string byte)
    in
    let answer = head "" in
    (match String.starts_with ~prefix:"HTTP/1.1 101" answer with true -> () | false -> failed ("the link was refused: " ^ answer));
    socket
  in
  let send socket text =
    let length = String.length text in
    let header =
      let size = Bytes.create 8 in
      Bytes.set_int64_be size 0 (Int64.of_int length);
      "\x81\xff" ^ Bytes.to_string size
    in
    let mask = "\x01\x02\x03\x04" in
    let frame = header ^ mask ^ String.mapi (fun at c -> Char.chr (Char.code c lxor Char.code mask.[at land 3])) text in
    let rec all from = match from < String.length frame with true -> all (from + Unix.write_substring socket frame from (String.length frame - from)) | false -> () in
    all 0
  in
  let cpu () =
    let reading = Unix.open_process_args_in "ps" [| "ps"; "-o"; "time="; "-p"; string_of_int pid |] in
    let line = String.trim (In_channel.input_all reading) in
    ignore (Unix.close_process_in reading);
    List.fold_left (fun total part -> (total *. 60.) +. float_of_string part) 0. (String.split_on_char ':' (String.map (function '-' -> ':' | c -> c) line))
  in
  let dying = link () in
  send dying
    (Yojson.Safe.to_string
       (Cloud_wire.Link.Up.batch_to_json
          (List.init 6000 (fun _ -> Cloud_wire.Link.Up.Open { stream = Cloud_wire.Stream.Id.fresh Cloud_seal.Entropy.octets; peer = credentials.device.id }))));
  Unix.sleepf 0.5;
  Unix.setsockopt_optint dying SO_LINGER (Some 0);
  Unix.close dying;
  Unix.sleepf 0.3;
  let started = Unix.gettimeofday () in
  (match devices () with Ok () -> () | Error report -> failed ("after a peer died mid-send, /devices did not answer within 1 s: " ^ report));
  let took = Unix.gettimeofday () -. started in
  let before = cpu () in
  Unix.sleepf 2.;
  let spent = cpu () -. before in
  (match spent < 0.5 with
  | true -> ()
  | false -> failed (Printf.sprintf "after a peer died mid-send, the server spent %.2f s of CPU in 2 idle seconds" spent));
  let silent = link () in
  let waited = Unix.gettimeofday () in
  let closed =
    let buffer = Bytes.create 4096 in
    let rec opcodes heard =
      match String.length heard >= 2 with
      | false -> (heard, [])
      | true -> (
          let short = Char.code heard.[1] land 0x7f in
          let header, length =
            match short with
            | 126 when String.length heard >= 4 -> (4, (Char.code heard.[2] lsl 8) lor Char.code heard.[3])
            | 127 when String.length heard >= 10 -> (10, Int64.to_int (String.get_int64_be heard 2))
            | 126 | 127 -> (max_int, 0)
            | short -> (2, short)
          in
          match header <> max_int && String.length heard >= header + length with
          | false -> (heard, [])
          | true ->
              let rest, later = opcodes (String.sub heard (header + length) (String.length heard - header - length)) in
              (rest, (Char.code heard.[0] land 0x0f) :: later))
    in
    let rec drained heard =
      match Unix.read silent buffer 0 4096 with
      | 0 -> true
      | read -> (
          let rest, seen = opcodes (heard ^ Bytes.sub_string buffer 0 read) in
          List.mem 0x8 seen || drained rest)
      | exception Unix.Unix_error ((EAGAIN | EWOULDBLOCK), _, _) -> false
      | exception Unix.Unix_error (ECONNRESET, _, _) -> true
    in
    drained ""
  in
  Unix.close silent;
  match closed with
  | true ->
      Printf.printf "a peer killed mid-send: /devices answered in %.2f s and the server spent %.2f s of CPU in 2 s; a silent link was closed after %.1f s\n" took spent
        (Unix.gettimeofday () -. waited);
      finish 0
  | false -> failed "a silent link was still open 3 s after it last spoke, with an idle limit of 1 s"
