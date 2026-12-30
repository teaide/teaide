(* A TeaIDE whose daemon is the real one and whose core only holds the project's lock, serves a WebSocket that answers
   every call (a "late" one a second later) and writes it down, and starts and ends the way the project's [manner] file says. *)
open Lwt.Syntax

let alive role =
  Option.iter
    (fun folder -> Out_channel.with_open_bin (Filename.concat folder (string_of_int (Unix.getpid ()))) (fun channel -> output_string channel role))
    (Sys.getenv_opt "FAKE_ALIVE")

let answered ~folder ~after input output =
  let exactly length =
    let buffer = Bytes.create length in
    Lwt.map (fun () -> Bytes.to_string buffer) (Lwt_io.read_into_exactly input buffer 0 length)
  in
  let rec next () =
    let* head = exactly 2 in
    let* length =
      match Char.code head.[1] land 0x7f with
      | 126 -> Lwt.map (fun size -> String.get_uint16_be size 0) (exactly 2)
      | 127 -> Lwt.map (fun size -> Int64.to_int (String.get_int64_be size 0)) (exactly 8)
      | short -> Lwt.return short
    in
    let* mask = exactly 4 in
    let* payload = exactly length in
    let text = String.mapi (fun at c -> Char.chr (Char.code c lxor Char.code mask.[at land 3])) payload in
    let* () =
      match Yojson.Safe.Util.(member "call" (member "payload" (Yojson.Safe.from_string text))) with
      | `String call ->
          Out_channel.with_open_gen [ Open_append; Open_creat ] 0o600 (Filename.concat folder "calls") (fun channel -> output_string channel "call\n");
          Lwt.async (fun () ->
              Lwt.catch
                (fun () ->
                  let* () = Duration.sleep after in
                  let reply = Yojson.Safe.to_string (`Assoc [ ("reply", (Protocol.reply_to_json (Tool_answered { call; result = `Bool true }) :> Yojson.Safe.t)) ]) in
                  let* () = Lwt_io.write output (Printf.sprintf "\x81\x7e%c%c%s" (Char.chr (String.length reply lsr 8)) (Char.chr (String.length reply land 0xff)) reply) in
                  Lwt_io.flush output)
                (fun _ -> Lwt.return_unit));
          Lwt.return_unit
      | _ -> Lwt.return_unit
    in
    next ()
  in
  next ()

let rec core folder =
  let manner = String.split_on_char ' ' (In_channel.with_open_bin (Filename.concat folder "manner") In_channel.input_all) in
  let has word = List.mem word manner in
  if has "broken" then exit 1;
  let project = Unix.realpath folder in
  match Node.Lock.take ~project ~home:(Sys.getenv "TEAIDE_HOME") with
  | Error (`Lock (Node.Lock.Unwritable report)) -> failwith report
  | Ok (Running holder) -> (
      match Node.Lock.followed ~project holder ~served:(fun _ address -> Printf.printf "TeaIDE: %s\n%!" address) with
      | Never_served -> core folder
      | Left -> exit 1)
  | Ok (Held lock) ->
      at_exit (fun () -> Node.Lock.release lock);
      if has "slow" then Unix.sleepf 0.4;
      Lwt_main.run
        (List.iter
           (fun signal -> ignore (Lwt_unix.on_signal signal (fun _ -> if not (has "wedged") then exit 0)))
           [ Sys.sigterm; Sys.sigint; Sys.sighup ];
         Option.iter (fun owner -> Lwt.async (fun () -> Lwt.map (fun () -> exit 0) (Node.Lifetime.ended owner))) (Node.Lifetime.given ());
         let seat = Resting.Seat.taken () in
         let port = Option.fold ~none:0 ~some:(fun (seat : Resting.Seat.t) -> seat.port) seat in
         let socket = Lwt_unix.socket ~cloexec:true PF_INET SOCK_STREAM 0 in
         Lwt_unix.setsockopt socket SO_REUSEADDR true;
         let* () = Lwt_unix.bind socket (ADDR_INET (Unix.inet_addr_loopback, port)) in
         Lwt_unix.listen socket 64;
         let port = match Lwt_unix.getsockname socket with ADDR_INET (_, port) -> port | ADDR_UNIX _ -> 0 in
         let token = Option.fold ~none:(Printf.sprintf "%064x" (Unix.getpid ())) ~some:(fun (seat : Resting.Seat.t) -> seat.token) seat in
         let address = Printf.sprintf "http://127.0.0.1:%d/?token=%s" port token in
         Node.Lock.serving lock address;
         Printf.printf "TeaIDE: %s\n%!" address;
         let served fd =
           let input = Lwt_io.of_fd ~mode:Lwt_io.input fd and output = Lwt_io.of_fd ~mode:Lwt_io.output fd in
           let* asked = Lwt_io.read_line input in
           let rec headers () = Lwt.bind (Lwt_io.read_line input) (function "" | "\r" -> Lwt.return_unit | _ -> headers ()) in
           let* () = headers () in
           match Re.execp (Re.compile (Re.str Resting.Standing.path)) asked with
           | true ->
               let standing : Resting.Standing.t = if has "idle" then Idle else Working in
               let* () = Lwt_io.write output ("HTTP/1.1 200 OK\r\nConnection: close\r\n\r\n" ^ Yojson.Basic.to_string (Resting.Standing.to_json standing)) in
               Lwt_io.close output
           | false ->
               let* () = Lwt_io.write output "HTTP/1.1 101 Switching Protocols\r\n\r\n" in
               let* () = Lwt_io.flush output in
               answered ~folder ~after:(if has "late" then Duration.of_seconds 1. else Duration.zero) input output
         in
         let rec accept () =
           let* fd, _ = Stream_socket.accepted socket in
           Lwt.async (fun () -> Lwt.finalize (fun () -> Lwt.catch (fun () -> served fd) (fun _ -> Lwt.return_unit)) (fun () -> Lwt.catch (fun () -> Lwt_unix.close fd) (fun _ -> Lwt.return_unit)));
           accept ()
         in
         accept ())

let () =
  let executable = Sys.argv.(0) in
  match Array.to_list Sys.argv with
  | [ _; "core"; "--shell"; _; folder ] ->
      alive ("core " ^ folder);
      Sys.set_signal Sys.sigpipe Signal_ignore;
      core folder
  | [ _; "daemon"; "run" ] ->
      alive ("daemon " ^ Sys.getenv "TEAIDE_HOME");
      Lwt_main.run (Node.Daemon.run (Node.Home.resolve ()) ~executable)
  | [ _; "daemon"; "attach" ] -> Lwt_main.run (Node.Daemon.attach (Node.Home.resolve ()) ~executable)
  | _ -> exit 2
