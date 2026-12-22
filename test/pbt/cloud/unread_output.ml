let () =
  let server = Sys.argv.(1) in
  let port =
    let socket = Unix.socket PF_INET SOCK_STREAM 0 in
    Unix.bind socket (ADDR_INET (Unix.inet_addr_loopback, 0));
    let port = match Unix.getsockname socket with ADDR_INET (_, port) -> port | ADDR_UNIX _ -> 0 in
    Unix.close socket;
    port
  in
  let database = Filename.temp_file "teaide-cloud-unread" ".sqlite" in
  let unread, output = Unix.pipe () in
  let quiet = Unix.openfile "/dev/null" [ O_WRONLY ] 0 in
  let pid = Unix.create_process server [| server; "--port"; string_of_int port; "--db"; database |] Unix.stdin quiet output in
  Unix.close output;
  let asked () =
    match
      let socket = Unix.socket PF_INET SOCK_STREAM 0 in
      Fun.protect
        ~finally:(fun () -> Unix.close socket)
        (fun () ->
          Unix.setsockopt_float socket SO_RCVTIMEO 2.;
          Unix.setsockopt_float socket SO_SNDTIMEO 2.;
          Unix.connect socket (ADDR_INET (Unix.inet_addr_loopback, port));
          let request = Bytes.of_string "GET /devices HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n" in
          ignore (Unix.write socket request 0 (Bytes.length request));
          Unix.read socket (Bytes.create 512) 0 512)
    with
    | read -> Ok read
    | exception Unix.Unix_error (code, _, _) -> Error (Unix.error_message code)
  in
  let started = Instant.now () and patience = Duration.of_seconds 120. in
  let rec ready () =
    match (asked (), Unix.waitpid [ WNOHANG ] pid) with
    | Ok _, _ -> ()
    | Error report, (exited, _) when exited = pid -> failwith ("the server exited before it answered: " ^ report)
    | Error report, _ when Duration.compare (Instant.since started (Instant.now ())) patience > 0 -> failwith ("the server never started: " ^ report)
    | Error _, _ ->
        Unix.sleepf 0.05;
        ready ()
  in
  ready ();
  let answered = List.init 3000 Fun.id |> List.find_map (fun index -> Result.fold ~ok:(fun _ -> None) ~error:(fun report -> Some (index, report)) (asked ())) in
  Unix.kill pid Sys.sigterm;
  let rec exited tries =
    match (Unix.waitpid [ WNOHANG ] pid, tries) with
    | (0, _), 0 -> None
    | (0, _), _ ->
        Unix.sleepf 0.05;
        exited (tries - 1)
    | (_, status), _ -> Some status
  in
  let stopped = exited 40 in
  Option.fold ~none:(fun () -> Unix.kill pid Sys.sigkill) ~some:(fun _ () -> ()) stopped ();
  Unix.close unread;
  match (answered, stopped) with
  | None, Some _ -> print_endline "the cloud server answered 3000 requests with its output unread, and stopped on SIGTERM"
  | Some (index, report), _ ->
      Printf.printf "the cloud server stopped answering after %d requests with its output unread: %s\n" index report;
      exit 1
  | None, None ->
      print_endline "the cloud server was still running 2 s after SIGTERM";
      exit 1
