(* A core or a daemon that hangs is told of, never waited for without end; work that only takes long is left alone; and
   who asked and then closed its own side still reads every answer. *)
open QCheck2
open Lwt.Syntax

let call project : Node.Control.request = Call { project; integration = "agents"; tool = "waiting"; arguments = `Assoc [] }

(** A machine with project A open, whose core has this manner. *)
let opened manner work =
  let machine = Machine.made [ "A" ] in
  let project = Filename.concat machine.scratch "A" in
  Out_channel.with_open_bin (Filename.concat project "manner") (fun channel -> output_string channel manner);
  let signalled signal role = List.iter (fun (pid, plays) -> if plays = role then Unix.kill pid signal) (Machine.living machine) in
  Fun.protect ~finally:(fun () -> Machine.cleaned machine) (fun () ->
      Lwt_main.run
        (let* answer = Machine.asked machine "open" (Open { folder = project }) in
         match answer with
         | Error error -> Machine.failed machine (Yojson.Safe.to_string error)
         | Ok _ -> work machine project (Node.Home.socket (Node.Home.at machine.home)) signalled))

let ended machine what span answer =
  let* answer = Duration.timeout (Duration.of_seconds span) ~late:None (Lwt.map Option.some answer) in
  match answer with Some answer -> Lwt.return answer | None -> Machine.failed machine (what ^ " waits without end")

let hung_core calls =
  opened "" (fun machine project socket signalled ->
      let ask () = Node.Client.request ~socket (call project) in
      let written () = match In_channel.with_open_bin (Filename.concat project "calls") In_channel.input_lines with lines -> List.length lines | exception Sys_error _ -> 0 in
      let* first = ask () in
      if Result.is_error first then Machine.failed machine "a call to a core that is well fails";
      signalled Sys.sigstop ("core " ^ project);
      let* answers = ended machine "a call to a hung core" 45. (Lwt_list.map_p (fun () -> ask ()) (List.init calls ignore)) in
      List.iter
        (function
          | Error error when Node.Fault.code error = Some Core_silent -> ()
          | Ok answer | Error answer -> Machine.failed machine ("a hung core is told as " ^ Yojson.Safe.to_string answer))
        answers;
      signalled Sys.sigcont ("core " ^ project);
      let* again = ended machine "a call to a core that came back" 20. (ask ()) in
      Result.iter_error (fun error -> Machine.failed machine ("the core came back and is not reached: " ^ Yojson.Safe.to_string error)) again;
      let ran = written () in
      if ran > calls + 2 then Machine.failed machine (Printf.sprintf "%d calls ran %d times" (calls + 2) ran);
      Lwt.return_true)

let hung_daemon () =
  opened "" (fun machine _ socket signalled ->
      let home = Node.Home.at machine.home in
      signalled Sys.sigstop ("daemon " ^ machine.home);
      let* answers =
        ended machine "a hung daemon" 60.
          (Lwt.both (Node.Client.prompt ~socket Status) (Lwt.both (Node.Daemon.start home ~executable:machine.executable) (Node.Daemon.stop home End_cores)))
      in
      match answers with
      | Error _, (Error _, Error _) -> Lwt.return_true
      | _ -> Machine.failed machine "a hung daemon answers")

let half_closed asked =
  opened "late" (fun machine project socket _ ->
      let fd = Lwt_unix.socket ~cloexec:true PF_UNIX SOCK_STREAM 0 in
      let* () = Lwt_unix.connect fd (ADDR_UNIX socket) in
      let input = Lwt_io.of_fd ~mode:Lwt_io.input fd and output = Lwt_io.of_fd ~mode:Lwt_io.output ~close:Lwt.return fd in
      let line id = function
        | `Look -> Yojson.Safe.to_string (Node.Control.envelope_to_json { id; host = None; request = Projects })
        | `Call -> Yojson.Safe.to_string (Node.Control.envelope_to_json { id; host = None; request = call project })
        | `Broken -> Printf.sprintf {|{"id":"%s"}|} id
      in
      let* () = Lwt_list.iteri_s (fun at asked -> Lwt_io.write_line output (line (string_of_int at) asked)) asked in
      let* () = Lwt_io.flush output in
      Lwt_unix.shutdown fd SHUTDOWN_SEND;
      let* lines = ended machine "a connection whose asker closed its side" 20. (Lwt_stream.to_list (Lwt_io.read_lines input)) in
      let* () = Lwt_io.close input in
      let answered = List.filter_map (fun line -> Yojson.Safe.Util.(to_string_option (member "id" (Yojson.Safe.from_string line)))) lines in
      let wanted = List.mapi (fun at _ -> string_of_int at) asked in
      if List.sort compare answered <> List.sort compare wanted then
        Machine.failed machine (Printf.sprintf "asked %s, answered %s" (String.concat " " wanted) (String.concat " " answered));
      Lwt.return_true)

let () =
  let cases =
    [
      ( "core",
        Test.make ~name:"calls to a core that hangs are told it is silent, each runs at most once, and it is reached again when it comes back" ~count:1 ~print:Print.int (Gen.int_range 1 4) hung_core );
      ("daemon", Test.make ~name:"a daemon that hangs is told of by a look, a start and a stop" ~count:1 Gen.unit hung_daemon);
      ( "half",
        Test.make ~name:"whoever asks and closes its own side still reads every answer, though work takes far longer than a look at the core" ~count:(Pbt.count 4)
          ~print:(Print.list (function `Look -> "look" | `Call -> "call" | `Broken -> "broken"))
          Gen.(list_size (int_range 1 6) (oneof_list [ `Look; `Call; `Call; `Broken ]))
          half_closed );
    ]
  in
  Pbt.run (match Sys.getenv_opt "CASE" with None -> List.map snd cases | Some name -> List.filter_map (fun (case, test) -> if case = name then Some test else None) cases)
