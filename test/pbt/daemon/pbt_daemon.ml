(* One daemon and its cores under any order of requests, crashes, stops and starts, from one client or several at once.
   Once it is quiet, each open project has one live core, the one the daemon tells of, no other core or daemon is left,
   and every request had its answer. A core killed as it starts leaves its project failed until it is opened again. When it stops, nothing of it runs on. *)
open QCheck2
open Lwt.Syntax

type name = A | B | C [@@deriving show { with_path = false }]
type start = Prompt | Slow [@@deriving show { with_path = false }]
type finish = Willing | Wedged [@@deriving show { with_path = false }]
type use = Used | Idle [@@deriving show { with_path = false }]
type manner = { start : start; finish : finish; use : use } [@@deriving show { with_path = false }]

type step =
  | Open of name
  | Close of name
  | Call of name
  | Look
  | Crash_core of name
  | Crash_daemon
  | Stop_with_cores
  | Stop_leaving_cores
[@@deriving show { with_path = false }]

(** Steps begun together, each some milliseconds after the round began. *)
type round = (int * step) list [@@deriving show { with_path = false }]

type case = { manners : manner * manner * manner; rounds : round list } [@@deriving show { with_path = false }]

type told = { path : string; state : string; pid : int option; port : int option }

let holds { manners; rounds } =
  let machine = Machine.made [ "A"; "B"; "C" ] in
  let path name = Filename.concat machine.scratch (show_name name) in
  let written name { start; finish; use } =
    Out_channel.with_open_bin (Filename.concat (path name) "manner") (fun channel ->
        output_string channel
          (String.concat " " [ (match start with Prompt -> "" | Slow -> "slow"); (match finish with Willing -> "" | Wedged -> "wedged"); (match use with Used -> "" | Idle -> "idle") ]))
  in
  let a, b, c = manners in
  written A a;
  written B b;
  written C c;
  let home = Node.Home.at machine.home in
  let socket = Node.Home.socket home in
  let failed what = Machine.failed machine what in
  let within what answer = Machine.within machine what answer in
  let ask what request = Machine.asked machine what request in
  let living () = Machine.living machine in
  let daemon = "daemon " ^ machine.home in
  let projects () =
    let+ answer = ask "projects" Projects in
    let open Yojson.Safe.Util in
    match answer with
    | Error error -> failed ("the projects are not told: " ^ Yojson.Safe.to_string error)
    | Ok json ->
        List.map
          (fun project ->
            {
              path = to_string (member "path" project);
              state = to_string (member "state" project);
              pid = to_int_option (member "pid" project);
              port = to_int_option (member "port" project);
            })
          (to_list (member "projects" json))
  in
  let known name = Lwt.map (List.find_opt (fun project -> project.path = path name)) (projects ()) in
  let signalled signal role = List.iter (fun (pid, plays) -> if plays = role then try Unix.kill pid signal with Unix.Unix_error _ -> ()) (living ()) in
  let taken = function
    | Open name -> Lwt.map Option.some (ask "open" (Open { folder = path name }))
    | Close name -> Lwt.map Option.some (ask "close" (Close { project = path name }))
    | Call name -> Lwt.map Option.some (ask "call" (Call { project = path name; integration = "agents"; tool = "waiting"; arguments = `Assoc [] }))
    | Look -> Lwt.map Option.some (ask "projects" Projects)
    | Crash_core name -> signalled Sys.sigkill ("core " ^ path name); Lwt.return_none
    | Crash_daemon -> signalled Sys.sigkill daemon; Lwt.return_none
    | Stop_with_cores -> Lwt.map (fun _ -> None) (within "stop" (Node.Daemon.stop home End_cores))
    | Stop_leaving_cores -> Lwt.map (fun _ -> None) (within "stop" (Node.Daemon.stop home Keep_cores))
  in
  let round opened steps =
    let* answers =
      Lwt_list.map_p
        (fun (after, step) ->
          let* () = Duration.sleep (Duration.of_ms after) in
          Lwt.map (fun answer -> (step, answer)) (taken step))
        steps
    in
    match answers with
    | [ (Open name, Some (Ok _)) ] -> Lwt.return (name :: List.filter (( <> ) name) opened)
    | [ (Close name, Some (Ok _)) ] -> Lwt.return (List.filter (( <> ) name) opened)
    | [ (Call name, Some (Error _)) ] when not (List.mem name opened) -> Lwt.return opened
    | [ (step, Some (Error error)) ] -> failed (Printf.sprintf "%s alone fails: %s" (show_step step) (Yojson.Safe.to_string error))
    | [ (_, (Some (Ok _) | None)) ] -> Lwt.return opened
    | _ -> Lwt_list.filter_s (fun name -> Lwt.map Option.is_some (known name)) [ A; B; C ]
  in
  let standing opened =
    let+ projects = projects () in
    let live = living () in
    let missed name =
      let cores = List.filter_map (fun (pid, role) -> if role = "core " ^ path name then Some pid else None) live in
      let said = Printf.sprintf "%s %s, live cores: %s" (show_name name) in
      let cores_said = String.concat " " (List.map string_of_int cores) in
      match (List.find_opt (fun project -> project.path = path name) projects, List.mem name opened, cores) with
      | None, false, [] | Some { state = "stopped"; port = Some _; _ }, true, [] -> None
      | Some { state = "running"; pid = Some pid; _ }, true, [ core ] when pid = core -> None
      | None, _, _ -> Some (said "is not told" cores_said)
      | Some project, _, _ -> Some (said (Printf.sprintf "is told as %s pid %s" project.state (Option.fold ~none:"none" ~some:string_of_int project.pid)) cores_said)
    in
    List.filter_map missed [ A; B; C ] @ match List.filter (fun (_, role) -> role = daemon) live with [ _ ] -> [] | daemons -> [ Printf.sprintf "%d daemons live" (List.length daemons) ]
  in
  let crashed = List.concat_map (List.filter_map (function _, Crash_core name -> Some name | _ -> None)) rounds in
  let rec settled opened until =
    let* projects = projects () in
    let* () =
      Lwt_list.iter_s
        (fun name ->
          match List.find_opt (fun project -> project.path = path name) projects with
          | Some { state = "failed"; _ } -> Lwt.map ignore (ask "open again" (Open { folder = path name }))
          | Some _ | None -> Lwt.return_unit)
        crashed
    in
    let* missed = standing opened in
    match missed with
    | [] -> Lwt.return_unit
    | missed when Unix.gettimeofday () > until -> failed (String.concat "; " missed)
    | _ -> Lwt.bind (Duration.sleep (Duration.of_ms 50)) (fun () -> settled opened until)
  in
  let rec ended until =
    match (List.exists (fun (_, role) -> role = daemon) (living ()), Unix.gettimeofday () > until) with
    | false, _ -> Lwt.return_unit
    | true, true -> failed "the daemon does not end"
    | true, false -> Lwt.bind (Duration.sleep (Duration.of_ms 10)) (fun () -> ended until)
  in
  Fun.protect ~finally:(fun () -> Machine.cleaned machine) (fun () ->
      Lwt_main.run
        (let* opened = Lwt_list.fold_left_s round [] rounds in
         let* () = settled opened (Unix.gettimeofday () +. 20.) in
         let* _ = within "stop" (Node.Daemon.stop home End_cores) in
         let* () = ended (Unix.gettimeofday () +. 15.) in
         (match living () with
         | [] -> ()
         | left -> failed ("left behind the daemon: " ^ String.concat ", " (List.map (fun (pid, role) -> Printf.sprintf "%s (%d)" role pid) left)));
         if Sys.file_exists socket then failed "the socket is left";
         Lwt.return_true))

let () =
  let open Gen in
  let name = oneof_list [ A; A; B; C ] in
  let step =
    oneof_weighted
      [
        (6, map (fun name -> Open name) name);
        (3, map (fun name -> Close name) name);
        (2, map (fun name -> Call name) name);
        (1, pure Look);
        (2, map (fun name -> Crash_core name) name);
        (1, pure Crash_daemon);
        (1, pure Stop_with_cores);
        (1, pure Stop_leaving_cores);
      ]
  in
  let round = oneof_weighted [ (2, map (fun step -> [ (0, step) ]) step); (3, list_size (int_range 2 4) (pair (int_range 0 300) step)) ] in
  let manner =
    map3
      (fun start finish use -> { start; finish; use })
      (oneof_list [ Prompt; Slow ])
      (oneof_weighted [ (5, pure Willing); (1, pure Wedged) ])
      (oneof_weighted [ (3, pure Used); (1, pure Idle) ])
  in
  Pbt.run
    [
      Test.make ~name:"however requests, crashes and stops meet, a project has one core, nothing is left behind and each request is answered" ~count:(Pbt.count 4)
        ~print:show_case
        (no_shrink (map2 (fun manners rounds -> { manners; rounds }) (triple manner manner manner) (list_size (int_range 1 5) round)))
        holds;
    ]
