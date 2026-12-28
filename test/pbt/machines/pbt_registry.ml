(* Machines are connected, connected again and disconnected in any order while the daemon answers late and links drop. What
   is mounted is what the list says is mounted, each stands as its link does, and the daemon keeps no link nobody has. *)
open QCheck2
open Lwt.Syntax

type answers = Connects | Refuses [@@deriving show { with_path = false }]

type step =
  | Connect of { host : string; access : [ `Reads | `Writes ]; after : int; answers : answers }
  | Disconnect of { host : string }
  | Link of { host : string; now : [ `Up | `Down ] }
[@@deriving show { with_path = false }]

let holds steps =
  let dir = Pbt.temp_dir "tt-reg" in
  let socket = Filename.concat (Filename.temp_dir "tt" "") "d" in
  let links = Hashtbl.create 4 and planned = Hashtbl.create 4 in
  let foreign text = Yojson.Safe.from_string text in
  let answering (request : Node.Control.request) =
    match request with
    | Connect { target; _ } -> (
        let key = Node.Target.key target in
        let after, answers = Queue.pop (Hashtbl.find planned key) in
        let+ () = Duration.sleep (Duration.of_ms after) in
        match answers with
        | Connects ->
            Hashtbl.replace links key `Up;
            Ok (`Assoc [])
        | Refuses -> Error (foreign {|{"code":"host_unreachable","report":"no route"}|}))
    | Disconnect { host } ->
        Hashtbl.remove links host;
        Lwt.return_ok (`Assoc [])
    | Hosts ->
        let told key link hosts =
          `Assoc [ ("id", `String key); ("state", `String (match link with `Up -> "connected" | `Down -> "reconnecting")) ] :: hosts
        in
        let answer = Ok (`Assoc [ ("hosts", `List (Hashtbl.fold told links [])) ]) in
        let+ () = Duration.sleep (Duration.of_ms 6) in
        answer
    | _ -> Lwt.return_error (foreign {|{"code":"bad_request"}|})
  in
  let served _ (input, output) =
    let* line = Lwt_io.read_line input in
    match Node.Control.envelope_of_json (Yojson.Safe.from_string line) with
    | Error _ -> Lwt.return_unit
    | Ok { id; request; _ } ->
        let* outcome = answering request in
        let* () = Lwt_io.write_line output (Yojson.Safe.to_string (Node.Control.answer_to_json { answered = id; outcome })) in
        Lwt_io.flush output
  in
  let core = Servers.Core.started ~widest:(fun mounts -> Servers.Mounts.granted mounts ~project:dir ~apis:[] ~untrusted:[]) in
  let mounts = Servers.Core.mounts core in
  let kept = Servers.Mounts.named mounts in
  let log = Result.get_ok (Log.open_ ~dir) in
  let machines, mounted, linked =
    Lwt_main.run
      (let* server = Lwt_io.establish_server_with_client_address (Unix.ADDR_UNIX socket) (fun from line -> Lwt.catch (fun () -> served from line) (fun _ -> Lwt.return_unit)) in
       let registry = Machines.Registry.create ~every:(Duration.of_ms 5) log ~session:(Protocol.Session_id "s") ~project:dir ~socket:(Some socket) mounts in
       let taken = function
         | Connect { host; access; after; answers } ->
             let queue = match Hashtbl.find_opt planned host with Some queue -> queue | None -> Queue.create () in
             Hashtbl.replace planned host queue;
             Queue.push (after, answers) queue;
             Lwt.map ignore
               (Machines.Registry.connect registry
                  { host; path = None; jump = None; trust = Known_hosts; access = (match access with `Reads -> Machine_reads | `Writes -> Machine_writes) })
         | Disconnect { host } -> Lwt.map ignore (Machines.Registry.disconnect registry host)
         | Link { host; now } ->
             if Hashtbl.mem links host then Hashtbl.replace links host now;
             Lwt.return_unit
       in
       let* () = Lwt_list.iter_p (fun (at, step) -> Lwt.bind (Duration.sleep (Duration.of_ms (at * 4))) (fun () -> taken step)) (List.mapi (fun at step -> (at, step)) steps) in
       let* () = Duration.sleep (Duration.of_ms 60) in
       let machines = Machines.Registry.machines registry in
       let linked = List.of_seq (Hashtbl.to_seq links) in
       let mounted = List.filter (fun name -> not (List.mem name kept)) (Servers.Mounts.named mounts) in
       List.iter (fun (machine : Machines.Registry.machine) -> ignore (Machines.Registry.disconnect registry machine.alias)) machines;
       let+ () = Lwt_io.shutdown_server server in
       (machines, mounted, linked))
  in
  let listed =
    List.filter_map
      (fun (machine : Machines.Registry.machine) ->
        match machine.state with
        | Connected { mount } | Offline { mount; _ } -> Some mount
        | Failed _ -> None
        | Connecting -> Test.fail_reportf "%s still connects" machine.alias)
      machines
  in
  let sorted = List.sort String.compare in
  if sorted listed <> sorted (List.map (fun name -> "/" ^ name) mounted) then
    Test.fail_reportf "listed as mounted: %s; mounted: %s" (String.concat " " listed) (String.concat " " mounted);
  List.iter
    (fun (machine : Machines.Registry.machine) ->
      match (machine.state, List.assoc_opt machine.key linked) with
      | Connected _, Some `Up | Offline _, (Some `Down | None) | (Failed _ | Connecting), _ -> ()
      | Connected _, (Some `Down | None) -> Test.fail_reportf "%s is said to be connected" machine.key
      | Offline _, Some `Up -> Test.fail_reportf "%s is said to be offline" machine.key)
    machines;
  List.for_all
    (fun (key, _) ->
      List.exists (fun (machine : Machines.Registry.machine) -> machine.key = key) machines || Test.fail_reportf "the daemon still holds a link to %s" key)
    linked

let () =
  let step =
    Gen.(
      let host = oneof_list [ "box"; "ada@box"; "db.example" ] in
      oneof_weighted
        [
          ( 4,
            map2
              (fun (host, access) (after, answers) -> Connect { host; access; after; answers })
              (pair host (oneof_list [ `Reads; `Writes ]))
              (pair (int_range 0 30) (oneof_weighted [ (3, pure Connects); (1, pure Refuses) ])) );
          (2, map (fun host -> Disconnect { host }) host);
          (2, map2 (fun host now -> Link { host; now }) host (oneof_list [ `Up; `Down ]));
        ])
  in
  Pbt.run
    [
      Test.make ~name:"what is mounted is what the list says, however connecting, disconnecting and broken links meet" ~count:(Pbt.count 60)
        ~print:Print.(list show_step)
        Gen.(list_size (int_range 0 10) step)
        holds;
    ]
