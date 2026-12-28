(* A project on another machine under any order of requests while its connection, its daemon and its cores end and come
   back. Every request is answered; once it is quiet the host is connected, each project opened there has one core that
   the page's address here reaches; and a host let go leaves no ssh behind. *)
open QCheck2
open Lwt.Syntax

type name = A | B [@@deriving show { with_path = false }]

type step =
  | Connect
  | Disconnect
  | Open of name
  | Look
  | Lose_connection
  | Block of int  (** No connection can be made for so many milliseconds. *)
  | Crash_remote_daemon
  | Stop_remote_daemon of Node.Cli.cores [@printer fun formatter _ -> Format.pp_print_string formatter "Stop_remote_daemon"]
  | Crash_core of name
  | Restart_daemon_here
  | Crash_daemon_here
[@@deriving show { with_path = false }]

type rounds = (int * step) list list [@@deriving show { with_path = false }]

let holds rounds =
  let machine = Machine.made [ "A"; "B"; "over" ] in
  let within name = Filename.concat machine.scratch name in
  let path name = within (show_name name) in
  List.iter (fun name -> Out_channel.with_open_bin (Filename.concat (path name) "manner") (fun channel -> output_string channel "")) [ A; B ];
  let down = within "down" and over = within "over/.teaide" in
  Unix.link (Filename.concat (Sys.getcwd ()) "fake_ssh.exe") (within "bin/ssh");
  Unix.putenv "FAKE_DOWN" down;
  Unix.putenv "TEAIDE_SSH" (within "bin/ssh");
  Unix.putenv "SHELL" "/bin/sh";
  let failed what = Machine.failed machine what in
  let ask what ?host request = Machine.asked machine what ?host request in
  let host = "box" in
  let remote : Node.Cli.remote =
    {
      target = Result.get_ok (Node.Target.parse host);
      config = None;
      home = Some (Result.get_ok (Node.Remote_home.parse over));
      trust = Known_hosts;
      jump = [];
      env = [];
    }
  in
  let signalled signal role = List.iter (fun (pid, plays) -> if plays = role then try Unix.kill pid signal with Unix.Unix_error _ -> ()) (Machine.living machine) in
  let there = "daemon " ^ over in
  let taken = function
    | Connect -> Lwt.map Option.some (ask "connect" (Connect remote))
    | Disconnect -> Lwt.map Option.some (ask "disconnect" (Disconnect { host }))
    | Open name -> Lwt.map Option.some (ask "open" ~host (Open { folder = path name }))
    | Look -> Lwt.map Option.some (ask "projects" ~host Projects)
    | Lose_connection -> signalled Sys.sigkill "ssh"; Lwt.return_none
    | Block time ->
        Out_channel.with_open_bin down ignore;
        let+ () = Duration.sleep (Duration.of_ms time) in
        (try Sys.remove down with Sys_error _ -> ());
        None
    | Crash_remote_daemon -> signalled Sys.sigkill there; Lwt.return_none
    | Stop_remote_daemon cores ->
        (match Sys.file_exists over with
        | true -> Lwt.map (fun _ -> None) (Machine.within machine "stop there" (Node.Daemon.stop (Node.Home.at over) cores))
        | false -> Lwt.return_none)
    | Crash_core name -> signalled Sys.sigkill ("core " ^ path name); Lwt.return_none
    | Crash_daemon_here -> signalled Sys.sigkill ("daemon " ^ machine.home); Lwt.return_none
    | Restart_daemon_here -> Lwt.map (fun _ -> None) (Machine.within machine "stop" (Node.Daemon.stop (Node.Home.at machine.home) Keep_cores))
  in
  let round opened steps =
    let+ answers =
      Lwt_list.map_p
        (fun (after, step) ->
          let* () = Duration.sleep (Duration.of_ms after) in
          Lwt.map (fun answer -> (step, answer)) (taken step))
        steps
    in
    (match answers with
    | [ ((Connect as step), Some (Error error)) ] -> failed (Printf.sprintf "%s alone fails: %s" (show_step step) (Yojson.Safe.to_string error))
    | _ -> ());
    List.filter_map (function Open name, Some (Ok _) -> Some name | _ -> None) answers @ opened
  in
  let reached name =
    let* answer = ask "open at the end" ~host (Open { folder = path name }) in
    match answer with
    | Error error -> failed (Printf.sprintf "%s does not open: %s" (show_name name) (Yojson.Safe.to_string error))
    | Ok json ->
        let project = Yojson.Safe.Util.member "project" json in
        let url = Uri.of_string (Yojson.Safe.Util.(to_string (member "url" project))) and pid = Yojson.Safe.Util.(to_int (member "pid" project)) in
        let cores = List.filter_map (fun (pid, role) -> if role = "core " ^ path name then Some pid else None) (Machine.living machine) in
        if cores <> [ pid ] then failed (Printf.sprintf "%s is told as %d and its cores are %s" (show_name name) pid (String.concat " " (List.map string_of_int cores)));
        let+ greeted =
          Machine.within machine "the page"
            (Lwt_io.with_connection
               (ADDR_INET (Unix.inet_addr_loopback, Option.get (Uri.port url)))
               (fun (input, output) ->
                 let* () = Lwt_io.write output "GET /ws HTTP/1.1\r\nHost: box\r\n\r\n" in
                 let* () = Lwt_io.flush output in
                 Lwt_io.read_line_opt input))
        in
        if not (Option.fold ~none:false ~some:(String.starts_with ~prefix:"HTTP/1.1 101") greeted) then failed (Printf.sprintf "%s is not reached at its address here: %s" (show_name name) (Option.value ~default:"closed" greeted))
  in
  let rec undisturbed until =
    let* hosts = ask "hosts" Hosts in
    let states = match hosts with Ok json -> Yojson.Safe.Util.(List.map (fun host -> to_string (member "state" host)) (to_list (member "hosts" json))) | Error error -> [ Yojson.Safe.to_string error ] in
    match (states, Unix.gettimeofday () > until) with
    | [ "connected" ], true -> Lwt.return_unit
    | [ "connected" ], false -> Lwt.bind (Duration.sleep (Duration.of_ms 20)) (fun () -> undisturbed until)
    | states, _ -> failed ("a connection nobody touches does not stay: " ^ String.concat ", " states)
  in
  let rec quiet until what missed =
    match (missed (), Unix.gettimeofday () > until) with
    | [], _ -> Lwt.return_unit
    | missed, true -> failed (what ^ ": " ^ String.concat ", " missed)
    | _, false -> Lwt.bind (Duration.sleep (Duration.of_ms 50)) (fun () -> quiet until what missed)
  in
  let soon () = Unix.gettimeofday () +. 15. in
  let sshs () = List.filter (( = ) "ssh") (List.map snd (Machine.living machine)) in
  Fun.protect
    ~finally:(fun () -> Machine.cleaned machine)
    (fun () ->
      Lwt_main.run
        (let* opened = Lwt_list.fold_left_s round [] rounds in
         let* connected = ask "connect at the end" (Connect remote) in
         (match connected with Ok _ -> () | Error error -> failed ("the host does not connect at the end: " ^ Yojson.Safe.to_string error));
         let* () = undisturbed (Unix.gettimeofday () +. 0.6) in
         let* () = Lwt_list.iter_s reached (List.sort_uniq compare opened) in
         let* () = quiet (soon ()) "daemons there" (fun () -> match List.filter (( = ) there) (List.map snd (Machine.living machine)) with [ _ ] -> [] | several -> "not one" :: several) in
         let* _ = ask "disconnect at the end" (Disconnect { host }) in
         let* () = quiet (soon ()) "left of a host let go" sshs in
         let* _ = Machine.within machine "stop" (Node.Daemon.stop (Node.Home.at machine.home) End_cores) in
         Lwt.return_true))

let () =
  let open Gen in
  let name = oneof_list [ A; A; B ] in
  let step =
    oneof_weighted
      [
        (4, pure Connect);
        (3, pure Disconnect);
        (5, map (fun name -> Open name) name);
        (1, pure Look);
        (2, pure Lose_connection);
        (1, map (fun time -> Block time) (int_range 50 800));
        (2, pure Crash_remote_daemon);
        (1, map (fun cores -> Stop_remote_daemon cores) (oneof_list [ Node.Cli.End_cores; Keep_cores ]));
        (1, map (fun name -> Crash_core name) name);
        (1, pure Restart_daemon_here);
        (1, pure Crash_daemon_here);
      ]
  in
  let round = oneof_weighted [ (2, map (fun step -> [ (0, step) ]) step); (2, list_size (int_range 2 4) (pair (oneof [ int_range 0 40; int_range 0 400 ]) step)) ] in
  Pbt.run
    [
      Test.make ~name:"a host's requests are answered and its projects reached, however its connection, daemon and cores end and come back" ~count:(Pbt.count 4)
        ~print:show_rounds
        (no_shrink (list_size (int_range 1 5) round))
        holds;
    ]
