(* An ssh whose other machine is this one: a master that holds the connection, and commands, checks and forwards that go
   through it and end with it. While the file "$FAKE_DOWN" is there, no new connection is made. *)
open Lwt.Syntax

let quietly f = Lwt.catch f (fun _ -> Lwt.return_unit)

let rec after flag = function
  | [] -> None
  | given :: value :: _ when String.equal given flag -> Some value
  | _ :: rest -> after flag rest

let joined one other =
  let rec pump from into buffer =
    let* count = Lwt_unix.read from buffer 0 (Bytes.length buffer) in
    match count with
    | 0 -> Lwt.return (Lwt_unix.shutdown into SHUTDOWN_SEND)
    | count ->
        let rec all at = if at = count then Lwt.return_unit else Lwt.bind (Lwt_unix.write into buffer at (count - at)) (fun sent -> all (at + sent)) in
        Lwt.bind (all 0) (fun () -> pump from into buffer)
  in
  Lwt.join [ quietly (fun () -> pump one other (Bytes.create 4096)); quietly (fun () -> pump other one (Bytes.create 4096)) ]

let listening address served =
  let socket = Lwt_unix.socket ~cloexec:true (Unix.domain_of_sockaddr address) SOCK_STREAM 0 in
  let* () = Lwt_unix.bind socket address in
  Lwt_unix.listen socket 16;
  let rec accept () =
    let* fd, _ = Lwt_unix.accept ~cloexec:true socket in
    Lwt.async (fun () -> Lwt.finalize (fun () -> quietly (fun () -> served fd)) (fun () -> quietly (fun () -> Lwt_unix.close fd)));
    accept ()
  in
  Lwt.async accept;
  Lwt.return_unit

let master control =
  let served fd =
    let input = Lwt_io.of_fd ~mode:Lwt_io.input fd and output = Lwt_io.of_fd ~mode:Lwt_io.output fd in
    let said text = Lwt.bind (Lwt_io.write_line output text) (fun () -> Lwt_io.flush output) in
    let* asked = Lwt_io.read_line input in
    match String.split_on_char ' ' asked with
    | [ "exit" ] -> exit 0
    | [ "forward"; path; port ] ->
        (try Sys.remove path with Sys_error _ -> ());
        let* () =
          listening (ADDR_UNIX path) (fun visitor ->
              let core = Lwt_unix.socket ~cloexec:true PF_INET SOCK_STREAM 0 in
              Lwt.finalize
                (fun () ->
                  let* () = Lwt_unix.connect core (ADDR_INET (Unix.inet_addr_loopback, int_of_string port)) in
                  joined visitor core)
                (fun () -> Lwt_unix.close core))
        in
        said "ok"
    | _ -> Lwt.bind (said "ok") (fun () -> Lwt.map ignore (Lwt_io.read input))
  in
  let* () = listening (ADDR_UNIX control) served in
  fst (Lwt.wait ())

let through control asked k =
  Lwt.catch
    (fun () ->
      let socket = Lwt_unix.socket ~cloexec:true PF_UNIX SOCK_STREAM 0 in
      let* () = Lwt_unix.connect socket (ADDR_UNIX control) in
      let input = Lwt_io.of_fd ~mode:Lwt_io.input socket and output = Lwt_io.of_fd ~mode:Lwt_io.output socket in
      let* () = Lwt_io.write_line output asked in
      let* () = Lwt_io.flush output in
      let* answered = Lwt_io.read_line_opt input in
      match answered with Some _ -> k (Lwt.map ignore (Lwt_io.read input)) | None -> Lwt.return 255)
    (fun _ -> Lwt.return 255)

let () =
  Out_channel.with_open_bin (Filename.concat (Sys.getenv "FAKE_ALIVE") (string_of_int (Unix.getpid ()))) (fun channel -> output_string channel "ssh");
  Sys.set_signal Sys.sigpipe Signal_ignore;
  let given = List.tl (Array.to_list Sys.argv) in
  let control = Option.get (after "-S" given) in
  Option.iter
    (fun owner -> Lwt.async (fun () -> Lwt.map (fun () -> exit 255) (Node.Lifetime.ended owner)))
    (Node.Lifetime.given ());
  exit
    (Lwt_main.run
       (match (after "-O" given, List.mem "-M" given) with
       | Some "forward", _ -> (
           match String.split_on_char ':' (Option.get (after "-L" given)) with
           | [ path; _; port ] -> through control (String.concat " " [ "forward"; path; port ]) (fun _ -> Lwt.return 0)
           | _ -> Lwt.return 2)
       | Some asked, _ -> through control asked (fun _ -> Lwt.return 0)
       | None, true when Sys.file_exists (Sys.getenv "FAKE_DOWN") ->
           prerr_endline "ssh: connect to host box port 22: Connection refused";
           Lwt.return 255
       | None, true -> master control
       | None, false ->
           through control "run" (fun lost ->
               let process = Lwt_process.open_process ("/bin/sh", [| "/bin/sh"; "-c"; List.nth given (List.length given - 1) |]) in
               let rec pump from into =
                 let* text = Lwt_io.read ~count:4096 from in
                 match text with "" -> Lwt.return_unit | text -> Lwt.bind (Lwt_io.write into text) (fun () -> Lwt.bind (Lwt_io.flush into) (fun () -> pump from into))
               in
               let told = quietly (fun () -> pump process#stdout Lwt_io.stdout) in
               Lwt.async (fun () -> Lwt.bind (quietly (fun () -> pump Lwt_io.stdin process#stdin)) (fun () -> quietly (fun () -> Lwt_io.close process#stdin)));
               let* ended = Lwt.pick [ Lwt.bind process#status (fun status -> Lwt.map (fun () -> Some status) told); Lwt.map (fun () -> None) lost ] in
               match ended with
               | Some (WEXITED code) -> Lwt.return code
               | Some (WSIGNALED _ | WSTOPPED _) -> Lwt.return 255
               | None ->
                   process#kill Sys.sighup;
                   Lwt.return 255)))
