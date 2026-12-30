(* A listener outlasts a time with no free file descriptors: once some are free, whoever comes is let in. Those who came
   meanwhile may be lost, as macOS drops them. And a connection the core ended leaves no descriptor behind. *)
open QCheck2
open Lwt.Syntax

let survives visitors =
  let folder = Unix.realpath (Filename.temp_dir ~temp_dir:"/tmp" "ta" "") in
  let address = Unix.ADDR_UNIX (Filename.concat folder "s") in
  let listener = Stream_socket.opened PF_UNIX in
  let taken = ref [] in
  let rec exhausted () =
    match Unix.openfile "/dev/null" [ O_RDONLY; O_CLOEXEC ] 0 with
    | fd -> taken := fd :: !taken; exhausted ()
    | exception Unix.Unix_error (EMFILE, _, _) -> ()
  in
  let freed () = List.iter Unix.close !taken; taken := [] in
  Fun.protect ~finally:(fun () -> freed (); ignore (Sys.command ("rm -rf " ^ Filename.quote folder))) (fun () ->
      Lwt_main.run
        (let* () = Lwt_unix.bind listener address in
         Lwt_unix.listen listener 16;
         let* clients = Lwt_list.map_s (fun () -> let fd = Stream_socket.opened PF_UNIX in Lwt.map (fun () -> fd) (Lwt_unix.connect fd address)) (List.init visitors ignore) in
         exhausted ();
         let let_in = ref [] and all, enough = Lwt.wait () in
         let rec accepting () =
           let* fd, _ = Stream_socket.accepted listener in
           let_in := fd :: !let_in;
           let* text = Lwt_io.read_line_opt (Lwt_io.of_fd ~mode:Lwt_io.input ~close:Lwt.return fd) in
           match text with Some _ -> Lwt.return (Lwt.wakeup_later enough `Let_in) | None -> accepting ()
         in
         let listening = accepting () in
         let* () = Lwt.choose [ listening; Lwt_unix.sleep 0.12 ] in
         freed ();
         let* () = Lwt_list.iter_s Lwt_unix.close clients in
         let late = Stream_socket.opened PF_UNIX in
         let* () = Lwt_unix.connect late address in
         let* _ = Lwt_unix.write_string late "here\n" 0 5 in
         let* came = Duration.timeout (Duration.of_seconds 5.) ~late:`Lost all in
         let* () = Lwt_list.iter_s Lwt_unix.close (listener :: late :: !let_in) in
         Lwt.return (came = `Let_in)))

let kept_open rounds =
  let listener = Stream_socket.opened PF_INET in
  let held () = Array.length (Sys.readdir "/dev/fd") in
  Lwt_main.run
    (let* () = Lwt_unix.bind listener (ADDR_INET (Unix.inet_addr_loopback, 0)) in
     Lwt_unix.listen listener 16;
     let port = match Lwt_unix.getsockname listener with ADDR_INET (_, port) -> port | ADDR_UNIX _ -> 0 in
     let round () =
       let served =
         let* fd, _ = Stream_socket.accepted listener in
         let* _ = Lwt_unix.write_string fd "HTTP/1.1 101 Switching Protocols\r\n\r\n" 0 36 in
         let* () = Lwt_unix.sleep 0.005 in
         Lwt_unix.close fd
       in
       let* wire = Node.Wire.connect ~heard:ignore ~port ~token:"t" in
       let* () = served in
       match wire with Ok wire -> Node.Wire.closed wire | Error (`Wire _) -> Test.fail_report "not connected"
     in
     let* () = round () in
     let* () = Lwt_unix.sleep 0.02 in
     let before = held () in
     let* () = Lwt_list.iter_s round (List.init rounds ignore) in
     let* () = Lwt_unix.sleep 0.02 in
     let after = held () in
     let* () = Lwt_unix.close listener in
     if after > before then Test.fail_reportf "%d descriptors were open, then %d" before after;
     Lwt.return_true)

let () =
  Pbt.run [ Test.make ~name:"a listener that had no free descriptor lets in whoever comes once it has" ~count:(Pbt.count 5) ~print:Print.int (Gen.int_range 1 6) survives;
      Test.make ~name:"connections their core ended hold no descriptor" ~count:(Pbt.count 5) ~print:Print.int (Gen.int_range 1 12) kept_open ]
