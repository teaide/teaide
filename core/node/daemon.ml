open Lwt.Syntax
open Jsonkit.Primitives
open Derived.Lenient

(** A core this daemon runs, as [cores.json] keeps it. Without an address it was starting or ending. *)
type kept = { pid : int; port : int option; [@option] [@drop_default] token : string option [@option] [@drop_default] } [@@deriving json]

type state = Running [@name "running"] | Starting [@name "starting"] | Failed [@name "failed"] | Stopped [@name "stopped"]
[@@deriving json] [@@compact_variants]

(** A project as an answer tells it; a remote one also names its host. *)
type told = {
  host : string option; [@option] [@drop_default]
  id : string;
  path : string option; [@option]
  state : state;
  port : int option; [@option] [@drop_default]
  token : string option; [@option] [@drop_default]
  url : string option; [@option] [@drop_default]
  pid : int option; [@option] [@drop_default]
  error : string option; [@option] [@drop_default]
}
[@@deriving json]

type opened = { project : told; opened : string } [@@deriving json]
type listed = { projects : told list } [@@deriving json]
type closed = { project : string; was : string } [@@deriving to_json]
type sent = { sent : bool } [@@deriving to_json]
type stopping = { stopping : string } [@@deriving to_json]
type port = { id : string; local_port : int } [@@deriving to_json]

type linked =
  | Idle [@name "idle"]
  | Connected [@name "connected"]
  | Connecting [@name "connecting"]
  | Reconnecting [@name "reconnecting"]
  | Gave_up [@name "failed"]
[@@deriving to_json] [@@compact_variants]

(** A host as an answer tells it. *)
type machine = {
  id : string;
  target : string;
  name : string;
  state : linked;
  attempt : int option; [@option] [@drop_default]
  error : Derived.Foreign.t option; [@option] [@drop_default]
  build : string option; [@option]
  installing : Installing.t option; [@option] [@drop_default]
  joining : Joining.t option; [@option] [@drop_default]
  projects : port list;
}
[@@deriving to_json]

type hosts = { hosts : machine list } [@@deriving to_json]
type reached = { host : machine; remote : Derived.Foreign.t } [@@deriving to_json]
type offline = { code : Fault.Code.t; host : machine } [@@deriving to_json]

type status = {
  protocol : int;
  version : string;
  build : string option; [@option]
  pid : int;
  home : string;
  platform : string;
  projects : int;
  hosts : int;
}
[@@deriving json]

(** What a daemon says first on a channel. *)
type greeting = { protocol : int option; [@option] build : string option; [@option] pid : int option [@option] } [@@deriving json]

type hello = { hello : greeting } [@@deriving json]

(** The line that names a channel's session, so a request sent again is answered once. *)
type session = { session : string } [@@deriving json]

(** As much of a request as names it, to answer one that does not read. *)
type named = { id : string option [@option] } [@@deriving of_json]

type failed = { error : Derived.Foreign.t } [@@deriving to_json]

(** How a running core was started: by this daemon, or by an earlier one that left it running. *)
type parent = Spawned of Lwt_process.process_in | Adopted of int

(** What holds a resting core's address: a socket that wakes it, or nothing, when the address could not be held. *)
type door = Door of Lwt_unix.file_descr | No_door

(** Where a project's core stands. *)
type core =
  | Awaiting of unit Lwt.t  (** The last core on its folder has not ended yet; resolves as [Starting] does. *)
  | Starting of { process : Lwt_process.process_in; settled : unit Lwt.t  (** Resolves once it runs or has failed. *) }
  | Running of { parent : parent; port : int; token : string }
  | Resting of { seat : Resting.Seat.t; door : door Lwt.t }  (** Nobody needed it: its process ends, and its address is held until someone comes. *)
  | Failed of string
  | Ended

type project = { id : string; folder : Registry.Folder.t;  (** As it was opened: a move changes its path, never which folder it is. *) mutable core : core; mutable wire : Wire.t option; wiring : Lwt_mutex.t;  (** Held while [wire] is opened, so two calls never open two. *) mutable restarts : float list }

(** A loopback proxy for one remote project, and where that project's core listens now. *)
type proxied = { proxy : Proxy.t; mutable port : int }

type host = {
  mutable remote : Cli.remote;
  key : string;
  proxies : (string, proxied) Hashtbl.t;
  mutable installed : string option;  (** The remote build this daemon installed or found. *)
  mutable connection : connection option;  (** [None] while idle. *)
}

(** One connection to a host, dialed again as long as its link lasts. Its ssh is its own: what still goes on for one that was let go touches no later one. *)
and connection = {
  host : host;
  ssh : Ssh.t;
  mutable line : (Control.request, (Yojson.Safe.t, Yojson.Safe.t) result) Line.t;
  waiters : (int, (Yojson.Safe.t, Yojson.Safe.t) result Lwt.u) Hashtbl.t;
  channels : (int, Lwt_process.process) Hashtbl.t;  (** The process of each open channel, by its number in [line]. *)
  mutable master : Lwt_process.process_full option;
  mutable forwards : (int * string) list;  (** Remote ports forwarded through the current master, and their sockets. *)
  forwarding : Lwt_mutex.t;  (** One forward is set up at a time, so two connections never race for one socket. *)
  mutable joining : Joining.t option;  (** How far a connection under way has come, while one is. *)
  mutable fetching : string option;  (** The folder on the host a release is fetched into, while it is. *)
}

(** A core told to end that has not yet. *)
type leaving = { left : string; pid : int; folder : Registry.Folder.t; over : unit Lwt.t }

type phase = Serving | Stopping

type t = {
  home : Home.t;
  executable : string;
  www : string;
  build : string option;
  mutable registry : Registry.t;
  projects : (string, project) Hashtbl.t;
  mutable leaving : leaving list;
  mutable phase : phase;
  hosts : (string, host) Hashtbl.t;
  mutable connections : int;  (** How many were ever begun, which numbers their sockets. *)
  seen : (string, (Yojson.Safe.t, Yojson.Safe.t) result Lwt.t) Hashtbl.t;
  order : string Queue.t;
  stopped : unit Lwt.u;
  ended : unit Lwt.t;
  looking : Duration.t;  (** How often a core is asked whether anybody needs it. *)
}

let quietly f = Lwt.catch f (fun _ -> Lwt.return_unit)
let report exn = match exn with Unix.Unix_error (code, _, _) -> Unix.error_message code | other -> Printexc.to_string other

let write path json =
  let temporary = path ^ ".tmp" in
  Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_trunc ] 0o600 temporary (fun channel ->
      output_string channel (Yojson.Safe.pretty_to_string json));
  Unix.rename temporary path

let pid_of = function Spawned process -> process#pid | Adopted pid -> pid

let save t =
  let unserved pid : kept = { pid; port = None; token = None } in
  write (Home.registry t.home) (Registry.to_json t.registry);
  write (Home.cores t.home)
    (Derived.Keyed.to_json kept_to_json
       (Keyed
          (Hashtbl.fold
             (fun id project known ->
               match project.core with
               | Running { parent; port; token } -> (id, { pid = pid_of parent; port = Some port; token = Some token }) :: known
               | Starting { process; _ } -> (id, unserved process#pid) :: known
               | Awaiting _ | Resting _ | Failed _ | Ended -> known)
             t.projects
             (List.map (fun { left; pid; _ } -> (left, unserved pid)) t.leaving)))
      :> Yojson.Safe.t);
  write (Home.hosts t.home)
    (`List (Hashtbl.fold (fun _ host known -> Control.envelope_to_json { id = host.key; host = None; request = Connect host.remote } :: known) t.hosts []))

let living pid = match Unix.kill pid 0 with () -> `Alive | exception Unix.Unix_error _ -> `Gone
let core_patience = Duration.of_seconds 120.

let rec launch ?seat t (project : project) =
  let tail path = match In_channel.with_open_bin path In_channel.input_all with text -> String.sub text (max 0 (String.length text - 600)) (min 600 (String.length text)) | exception Sys_error _ -> "" in
  let begun (entry : Registry.entry) =
    let settled, settle = Lwt.wait () in
    let awaiting = Awaiting settled in
    project.core <- awaiting;
    let spawned () =
      let logged = Filename.concat (Home.logs t.home) (project.id ^ ".log") in
      let log = Unix.openfile logged [ Unix.O_WRONLY; O_CREAT; O_APPEND; O_CLOEXEC ] 0o600 in
      let ours variable = List.exists (fun prefix -> String.starts_with ~prefix variable) [ "TEAIDE_DAEMON_SOCKET="; "TEAIDE_PROJECT_ID="; Resting.Seat.variable ^ "=" ] in
      let env =
        Array.of_list
          (("TEAIDE_DAEMON_SOCKET=" ^ Home.socket t.home)
          :: ("TEAIDE_PROJECT_ID=" ^ project.id)
          :: Option.fold ~none:[] ~some:(fun seat -> [ Resting.Seat.variable ^ "=" ^ Resting.Seat.hand ~folder:t.home.run ~name:project.id seat ]) seat
          @ List.filter (fun variable -> not (ours variable)) (Array.to_list (Unix.environment ())))
      in
      let process = Lwt_process.open_process_in ~env ~stderr:(`FD_move log) (t.executable, [| t.executable; "core"; "--shell"; t.www; entry.folder.real |]) in
      let starting = Starting { process; settled } in
      project.core <- starting;
      save t;
      let pattern = Re.compile (Re.Perl.re "TeaIDE: http://127\\.0\\.0\\.1:([0-9]+)/\\?token=([0-9a-f]+)") in
      let rec first () =
        Lwt.bind (Lwt_io.read_line_opt process#stdout) (function
          | None -> Lwt.return_none
          | Some line -> (
              match Re.exec_opt pattern line with
              | Some found -> Lwt.return_some (int_of_string (Re.Group.get found 1), Re.Group.get found 2)
              | None -> first ()))
      in
      let* started = Duration.timeout core_patience ~late:None (first ()) in
      match (started, project.core == starting) with
      | Some (port, token), true ->
          let parent = Spawned process in
          project.core <- Running { parent; port; token };
          save t;
          Lwt.wakeup_later settle ();
          Lwt.async (fun () -> quietly (fun () -> Lwt.map ignore (Lwt_io.read process#stdout)));
          let* _ = process#status in
          exited t project parent
      | None, true ->
          process#terminate;
          project.core <- Failed ("the core did not start; its log ends with: " ^ tail logged);
          save t;
          Lwt.return_unit
      | (Some _ | None), false -> Lwt.return_unit
    in
    Lwt.async (fun () ->
        let* () = Lwt.join (List.filter_map (fun { folder; over; _ } -> match Registry.Folder.compared folder project.folder with Same -> Some over | Other -> None) t.leaving) in
        Lwt.finalize
          (fun () ->
            match project.core == awaiting with
            | true ->
                Lwt.catch spawned (fun problem ->
                    project.core <- Failed ("the core did not start: " ^ report problem);
                    Lwt.return_unit)
            | false -> Lwt.return_unit)
          (fun () ->
            if Lwt.is_sleeping settled then Lwt.wakeup_later settle ();
            Lwt.return_unit))
  in
  match t.phase with Serving -> Option.iter begun (Registry.find t.registry project.id) | Stopping -> ()

and exited t project parent =
  match project.core with
  | Running { parent = current; _ }
    when match (current, parent) with Spawned a, Spawned b -> a == b | Adopted a, Adopted b -> a = b | _ -> false ->
      project.wire <- None;
      let now = Unix.gettimeofday () and window = Duration.of_seconds 600. in
      project.restarts <- List.filter (fun at -> Duration.compare (Duration.between at now) window < 0) project.restarts;
      if List.length project.restarts >= 5 then (
        project.core <- Failed ("the core exited five times in " ^ Duration.said window);
        save t;
        Lwt.return_unit)
      else (
        project.restarts <- now :: project.restarts;
        project.core <- Ended;
        save t;
        let* () = Duration.sleep (Duration.of_seconds 1.) in
        (match (project.core, Registry.find t.registry project.id) with Ended, Some _ -> launch t project | _ -> ());
        Lwt.return_unit)
  | Running _ | Awaiting _ | Starting _ | Resting _ | Failed _ | Ended -> Lwt.return_unit

let shut = function Door door -> quietly (fun () -> Lwt_unix.close door) | No_door -> Lwt.return_unit

let ended parent =
  let gone =
    match parent with
    | Spawned process -> Lwt.map ignore process#status
    | Adopted pid ->
        let rec wait () = match living pid with `Gone -> Lwt.return_unit | `Alive -> Lwt.bind (Duration.sleep (Duration.of_ms 100)) wait in
        wait ()
  in
  let signalled signal = match parent with Spawned process -> process#kill signal | Adopted pid -> ( try Unix.kill pid signal with Unix.Unix_error _ -> ()) in
  signalled Sys.sigterm;
  let patience = Duration.of_seconds 5. in
  let* waited = Duration.timeout patience ~late:`Lingering (Lwt.protected (Lwt.map (fun () -> `Ended) gone)) in
  match waited with
  | `Ended -> Lwt.return_unit
  | `Lingering ->
      signalled Sys.sigkill;
      Duration.timeout patience ~late:() (Lwt.protected gone)

let stopped t project ~parent ~next =
  let over, finish = Lwt.wait () in
  project.core <- next;
  t.leaving <- { left = project.id; pid = pid_of parent; folder = project.folder; over } :: t.leaving;
  Option.iter (fun wire -> Lwt.async (fun () -> Wire.close wire)) project.wire;
  project.wire <- None;
  let+ () = ended parent in
  t.leaving <- List.filter (fun leaving -> leaving.over != over) t.leaving;
  Lwt.wakeup_later finish ()

let halt t project =
  match project.core with
  | Running { parent; _ } -> stopped t project ~parent ~next:Ended
  | Starting { process; _ } -> stopped t project ~parent:(Spawned process) ~next:Ended
  | Resting { door; _ } ->
      project.core <- Ended;
      Lwt.bind door shut
  | Awaiting _ | Failed _ | Ended ->
      project.core <- Ended;
      Lwt.return_unit

let started t project =
  let missing () =
    Fault.json
      (match (t.phase, Registry.find t.registry project.id) with
      | Stopping, _ -> { (Fault.coded Daemon_unreachable) with report = Some "the daemon is stopping" }
      | Serving, None -> { (Fault.coded Unknown_project) with project = Some project.id }
      | Serving, Some _ -> { (Fault.coded Core_late) with project = Some project.id; report = Some "it did not start" })
  in
  let* () = match project.core with Awaiting settled | Starting { settled; _ } -> Duration.timeout core_patience ~late:() settled | Running _ | Resting _ | Failed _ | Ended -> Lwt.return_unit in
  match project.core with
  | Running { port; token; _ } -> Lwt.return_ok (port, token)
  | Failed problem -> Lwt.return_error (Fault.json { (Fault.coded Core_failed) with project = Some project.id; report = Some problem })
  | Awaiting _ | Starting _ | Resting _ | Ended -> Lwt.return_error (missing ())

let rec running t project =
  match project.core with
  | Running { parent = Adopted pid as parent; _ } when living pid = `Gone ->
      Lwt.async (fun () -> exited t project parent);
      running t project
  | Running _ | Awaiting _ | Starting _ | Failed _ -> started t project
  | Ended ->
      launch t project;
      started t project
  | Resting { seat; door } as resting -> (
      let* door = door in
      match project.core == resting with
      | true ->
          launch ~seat t project;
          Lwt.async (fun () -> shut door);
          started t project
      | false -> running t project)

let rest t project ~parent ~(seat : Resting.Seat.t) =
  let held, hold = Lwt.wait () in
  let over = stopped t project ~parent ~next:(Resting { seat; door = held }) in
  save t;
  let* () = over in
  let wake socket =
    let* visitor, _ = Stream_socket.accepted socket in
    Lwt.finalize
      (fun () ->
        let* ready = running t project in
        Result.fold ready
          ~error:(fun _ -> Lwt.return_unit)
          ~ok:(fun (port, _) ->
            let core = Stream_socket.opened Unix.PF_INET in
            Lwt.finalize
              (fun () ->
                let* () = Lwt_unix.connect core (Unix.ADDR_INET (Unix.inet_addr_loopback, port)) in
                Proxy.joined visitor core)
              (fun () -> quietly (fun () -> Lwt_unix.close core))))
      (fun () -> quietly (fun () -> Lwt_unix.close visitor))
  in
  Lwt.catch
    (fun () ->
      let* socket = Proxy.held ~seat () in
      Lwt.wakeup_later hold (Door socket);
      Lwt.async (fun () -> quietly (fun () -> wake socket));
      Lwt.return_unit)
    (fun _ ->
      Lwt.wakeup_later hold No_door;
      Lwt.return_unit)

let rec attended t ~every (project : project) quiet =
  let* () = Duration.sleep every in
  let known = match Hashtbl.find_opt t.projects project.id with Some current when current == project -> `Kept | Some _ | None -> `Closed in
  match (known, project.core) with
  | `Closed, _ -> Lwt.return_unit
  | `Kept, (Awaiting _ | Starting _ | Resting _ | Failed _ | Ended) -> attended t ~every project Resting.Quiet.fresh
  | `Kept, (Running { parent; port; token } as seen) ->
      Result.fold (Resting.Seat.make ~port ~token)
        ~error:(fun _ -> Lwt.return_unit)
        ~ok:(fun seat ->
          let own = Option.fold ~none:0 ~some:(fun wire -> match Lwt.is_sleeping (Wire.closed wire) with true -> 1 | false -> 0) project.wire in
          let* standing = Resting.Standing.asked ~own seat in
          let quiet, verdict = Resting.Quiet.step quiet standing in
          let* () = match verdict with Rest when project.core == seen -> rest t project ~parent ~seat | Rest | Keep -> Lwt.return_unit in
          attended t ~every project quiet)

let describe t project =
  let told state : told =
    { host = None; id = project.id; path = Option.map (fun (entry : Registry.entry) -> entry.folder.real) (Registry.find t.registry project.id); state; port = None; token = None; url = None; pid = None; error = None }
  in
  match project.core with
  | Running { parent; port; token } ->
      {
        (told Running) with
        port = Some port;
        token = Some token;
        url = Some (Printf.sprintf "http://127.0.0.1:%d/?token=%s" port token);
        pid = Some (pid_of parent);
      }
  | Resting { seat = { port; token }; _ } ->
      { (told Stopped) with port = Some port; token = Some token; url = Some (Printf.sprintf "http://127.0.0.1:%d/?token=%s" port token) }
  | Awaiting _ | Starting _ -> told Starting
  | Failed problem -> { (told Failed) with error = Some problem }
  | Ended -> told Stopped

let project_of t (entry : Registry.entry) =
  match Hashtbl.find_opt t.projects entry.id with
  | Some project -> project
  | None ->
      let project = { id = entry.id; folder = entry.folder; core = Ended; wire = None; wiring = Lwt_mutex.create (); restarts = [] } in
      Hashtbl.replace t.projects entry.id project;
      Lwt.async (fun () -> quietly (fun () -> attended t ~every:t.looking project Resting.Quiet.fresh));
      project

let locate t text =
  Option.map
    (project_of t)
    (match Registry.find t.registry text with
    | Some entry -> Some entry
    | None ->
        Option.bind (Result.to_option (Registry.Folder.resolve text)) (fun (folder : Registry.Folder.t) ->
            List.find_opt
              (fun (entry : Registry.entry) -> match Registry.Folder.compared entry.folder folder with Same -> true | Other -> false)
              (Registry.entries t.registry)))

let wired t project ~port ~token wire =
  project.wire <- Some wire;
  let look seat =
    match Wire.awaited wire with
    | Nothing -> Lwt.return Hearing.Nothing_awaited
    | Answers -> Lwt.map (Option.fold ~none:Hearing.Mute ~some:(fun (_ : Resting.Standing.t) -> Hearing.There)) (Resting.Standing.told ~own:1 seat)
  in
  let rec listening seat hearing =
    let* looked = look seat in
    match Hearing.step hearing looked with
    | _, Give_up -> Lwt.return (Wire.silenced wire)
    | hearing, Look_again -> listening seat hearing
    | hearing, Wait -> Lwt.bind (Duration.sleep t.looking) (fun () -> listening seat hearing)
  in
  Result.iter
    (fun seat ->
      Lwt.async (fun () -> Lwt.pick [ Wire.closed wire; quietly (fun () -> Lwt.bind (Duration.sleep t.looking) (fun () -> listening seat Hearing.fresh)) ]))
    (Resting.Seat.make ~port ~token)

let on_core t project act =
  let* ready = running t project in
  match ready with
  | Error error -> Lwt.return_error error
  | Ok (port, token) ->
      let connected () =
        Lwt_mutex.with_lock project.wiring @@ fun () ->
        match project.wire with
        | Some wire when Lwt.is_sleeping (Wire.closed wire) -> Lwt.return_ok wire
        | Some _ | None -> (
            let* opened = Duration.timeout Resting.Standing.patience ~late:(Error (`Wire Wire.Silent)) (Wire.connect ~heard:ignore ~port ~token) in
            match opened with
            | Ok wire ->
                wired t project ~port ~token wire;
                Lwt.return_ok wire
            | Error (`Wire error) -> Lwt.return_error (Wire.json_of_error error))
      in
      let rec attempt again =
        let* wire = connected () in
        match wire with
        | Error error -> Lwt.return_error error
        | Ok wire -> (
            let* answered = act wire in
            match (answered, again) with
            | Ok result, _ -> Lwt.return_ok result
            | Error (`Refused problem), _ -> Lwt.return_error (Fault.json { (Fault.coded Tool_refused) with problem = Some (Foreign (Protocol.problem_to_json problem)) })
            | Error (`Wire Wire.Closed), `Again ->
                project.wire <- None;
                attempt `Once
            | Error (`Wire error), _ -> Lwt.return_error (Wire.json_of_error error))
      in
      attempt `Again

let swapped argv =
  match (Option.bind (Sys.getenv_opt "TEAIDE_SSH") (function "" -> None | ssh -> Some ssh), argv) with
  | Some ssh, _ :: rest -> ssh :: rest
  | Some _, [] | None, _ -> argv

let program argv = match swapped argv with first :: _ as argv -> (first, Array.of_list argv) | [] -> ("", [||])

let described host =
  let state, attempt, error =
    match Option.map (fun connection -> Line.state connection.line) host.connection with
    | None -> (Idle, None, None)
    | Some (Up _) -> (Connected, None, None)
    | Some (Down { attempt = 0 } | Dialing { attempt = 0 }) -> (Connecting, None, None)
    | Some (Down { attempt } | Dialing { attempt }) -> (Reconnecting, Some attempt, None)
    | Some (Closed (Error error)) -> (Gave_up, None, Some (Derived.Foreign.taken error))
    | Some (Closed (Ok _)) -> (Gave_up, None, None)
  in
  let joining = Option.bind host.connection (fun connection -> connection.joining) in
  {
    id = host.key;
    target = Target.to_string host.remote.target;
    name = Target.host_text host.remote.target;
    state;
    attempt;
    error;
    build = host.installed;
    installing = Option.bind joining Joining.release;
    joining;
    projects = Hashtbl.fold (fun id proxied known -> { id; local_port = proxied.proxy.port } :: known) host.proxies [];
  }

let carried_on connection next =
  match Line.state connection.line with Down _ | Dialing _ | Up _ -> next () | Closed _ -> Lwt.return_error (Fault.json { (Fault.coded Disconnected) with host = Some connection.host.key })

let release connection =
  Option.iter (fun (master : Lwt_process.process_full) -> master#kill Sys.sigterm) connection.master;
  connection.forwards <- []

let rec perform t connection actions =
  List.iter
    (function
      | Line.Transmit { channel; id; request } ->
          Option.iter
            (fun (channel : Lwt_process.process) ->
              Lwt.async (fun () ->
                  quietly (fun () ->
                      Lwt_io.atomic
                        (fun output ->
                          Lwt.bind
                            (Lwt_io.write_line output (Yojson.Safe.to_string (Control.envelope_to_json { id = string_of_int id; host = None; request })))
                            (fun () -> Lwt_io.flush output))
                        channel#stdin)))
            (Hashtbl.find_opt connection.channels channel)
      | Deliver { id; response } ->
          Option.iter
            (fun resolver ->
              Hashtbl.remove connection.waiters id;
              Lwt.wakeup_later resolver response)
            (Hashtbl.find_opt connection.waiters id)
      | Dial_after after ->
          connection.forwards <- [];
          Lwt.async (fun () -> Lwt.map (fun () -> step t connection Line.Due) (Duration.sleep after))
      | Dial { channel } -> Lwt.async (fun () -> dial t connection channel)
      | Close { channel } ->
          Option.iter (fun (process : Lwt_process.process) -> process#terminate) (Hashtbl.find_opt connection.channels channel);
          Hashtbl.remove connection.channels channel)
    actions

and step t connection event =
  let line, actions = Line.step connection.line event in
  connection.line <- line;
  perform t connection actions

and dial t connection number =
  let fail error =
    connection.joining <- None;
    match Fault.code error with
    | Some (Host_key_unknown | Host_key_changed | Auth_failed | Binary_mismatch | Install_failed | Download_failed | Checksum_mismatch | Build_incomplete) ->
        step t connection (Line.Abandoned (Error error));
        release connection
    | _ -> step t connection (Line.Failed { channel = number })
  in
  Lwt.catch
    (fun () ->
      connection.joining <- Some Signing_in;
      let* mastered = master connection in
      match mastered with
      | Error error -> Lwt.return (fail error)
      | Ok () -> (
          let* installed = install t connection in
          match installed with
          | Error error -> Lwt.return (fail error)
          | Ok () -> (
              connection.joining <- Some Starting;
              let* opened = channel t connection number `Upgrade in
              match opened with
              | Error error -> Lwt.return (fail error)
              | Ok () ->
                  connection.joining <- None;
                  step t connection (Line.Finished { channel = number });
                  Lwt.return_unit)))
    (fun exn -> Lwt.return (fail (Fault.json { (Fault.coded Ssh_failed) with report = Some (report exn) })))

and master connection =
  let check () = Lwt.map (function Unix.WEXITED 0 -> `Up | _ -> `Down) (Lwt_process.exec ~stdout:`Dev_null ~stderr:`Dev_null (program (Ssh.check connection.ssh))) in
  let* now = check () in
  carried_on connection @@ fun () ->
  match now with
  | `Up -> Lwt.return_ok ()
  | `Down ->
      (try Sys.remove connection.ssh.control with Sys_error _ -> ());
      let process = Lwt_process.open_process_full (program (Ssh.master connection.ssh)) in
      connection.master <- Some process;
      let* () = quietly (fun () -> Lwt_io.close process#stdin) in
      let errors = Buffer.create 256 in
      let reading =
        quietly (fun () ->
            let rec more () = Lwt.bind (Lwt_io.read_line_opt process#stderr) (function None -> Lwt.return_unit | Some line -> Buffer.add_string errors (line ^ "\n"); more ()) in
            more ())
      in
      Lwt.async (fun () ->
          let* _ = process#status in
          (match connection.master with
          | Some current when current == process ->
              connection.master <- None;
              Hashtbl.iter (fun _ (channel : Lwt_process.process) -> channel#terminate) connection.channels
          | Some _ | None -> ());
          Lwt.return_unit);
      let patience = Duration.of_seconds 20. and pause = Duration.of_ms 200 in
      let rec wait waited =
        match Lwt.state process#status with
        | Lwt.Return status ->
            let* () = reading in
            Lwt.return_error (Ssh.json_of_error (Ssh.classify connection.ssh ~status:(Exit_status.code (Exit_status.of_unix status)) (Buffer.contents errors)))
        | Lwt.Fail exn -> Lwt.return_error (Fault.json { (Fault.coded Ssh_failed) with report = Some (report exn) })
        | Lwt.Sleep -> (
            let* up = check () in
            match up with
            | `Up -> Lwt.return_ok ()
            | `Down when Duration.compare waited patience > 0 ->
                process#terminate;
                Lwt.return_error (Fault.json { (Fault.coded Host_unreachable) with host = Some connection.host.key; report = Some ("ssh did not connect in " ^ Duration.said patience) })
            | `Down ->
                let* () = Duration.sleep pause in
                wait (Duration.add waited pause))
      in
      wait Duration.zero

and remote_home connection = Option.fold ~none:".teaide" ~some:Remote_home.to_string connection.host.remote.home

and run_remote connection command =
  Children.within (program (Ssh.run connection.ssh command)) (fun process ->
      let* () = quietly (fun () -> Lwt_io.close process#stdin) in
      let* out, err = Lwt.both (Lwt_io.read process#stdout) (Lwt_io.read process#stderr) in
      let* status = process#status in
      Lwt.return (Exit_status.of_unix status, out, err))

and probe connection =
  let* status, out, err = run_remote connection (Bundle.probe_script ~home:(remote_home connection)) in
  match (status, Bundle.probed out) with
  | Exited 0, Some probed -> Lwt.return_ok probed
  | _ -> Lwt.return_error (Ssh.json_of_error (Ssh.classify connection.ssh ~status:(Exit_status.code status) err))

and fed connection ~script feed =
  let ssh = String.concat " " (List.map Filename.quote (swapped (Ssh.run connection.ssh ("sh -c '" ^ script ^ "'")))) in
  Children.within ("/bin/sh", [| "/bin/sh"; "-c"; feed ^ " | " ^ ssh |]) (fun process ->
      let* () = quietly (fun () -> Lwt_io.close process#stdin) in
      let* out, err = Lwt.both (Lwt_io.read process#stdout) (Lwt_io.read process#stderr) in
      let* status = process#status in
      Lwt.return (Exit_status.of_unix status, out, err))

and install t connection =
  let* probed = probe connection in
  match probed with
  | Error error -> Lwt.return_error error
  | Ok { platform; version; manifest } -> (
      let remote_build = Option.map Bundle.build_of_manifest manifest in
      let home = remote_home connection in
      let failed status output =
        Lwt.return_error
          (match Ssh.ended status with
          | Connection -> Ssh.json_of_error (Ssh.classify connection.ssh ~status:(Exit_status.code status) output)
          | Command -> Fault.json { (Fault.coded Install_failed) with output = Some (String.trim output) })
      in
      let upload source build =
        let feed =
          match source with
          | `Stage folder -> Printf.sprintf "COPYFILE_DISABLE=1 tar -c -h -f - -C %s ." (Filename.quote folder)
          | `Tar file -> "cat " ^ Filename.quote file
        in
        carried_on connection @@ fun () ->
        let* status, out, err = fed connection ~script:(Bundle.install_script ~home ~build) feed in
        (match source with `Stage folder -> ignore (Sys.command ("rm -rf " ^ Filename.quote folder)) | `Tar _ -> ());
        match (status, Bundle.outcome out) with
        | Exited 0, Some Installed -> (
            let* again = probe connection in
            match again with
            | Ok { manifest = Some manifest; _ } when Bundle.build_of_manifest manifest = build ->
                connection.host.installed <- Some build;
                Lwt.return_ok ()
            | Ok _ -> Lwt.return_error (Fault.json { (Fault.coded Checksum_mismatch) with build = Some build })
            | Error error -> Lwt.return_error error)
        | _ -> failed status (out ^ err)
      in
      let foreign = Result.to_option (Result.map (fun platform -> Filename.concat (Home.bundles t.home) (Platform.to_string platform ^ ".tar")) platform) in
      let kept missing =
        match (remote_build, version) with
        | Some build, Some installed when String.equal installed Version.number ->
            connection.host.installed <- Some build;
            Lwt.return_ok ()
        | (Some _ | None), _ ->
            Lwt.return_error
              (Fault.json
                 {
                   (Fault.coded Binary_mismatch) with
                   expected = (match missing with `Release -> Some Version.number | `Build -> None);
                   given = version;
                   local = Some (Result.fold ~ok:Platform.to_string ~error:(fun (`Platform error) -> Platform.explained error) (Platform.local ()));
                   remote = Some (Result.to_option (Result.map Platform.to_string platform));
                   fix =
                     Some
                       (Printf.sprintf "%sTeaIDE %s, which runs here, has no release to put there; build TeaIDE on a %s machine, run `teaide bundle FILE` there, and put the file at %s"
                          (Option.fold ~none:"" ~some:(fun installed -> Printf.sprintf "it holds TeaIDE %s, another version; " installed) version)
                          Version.number
                          (Result.fold ~ok:Platform.to_string ~error:(fun _ -> "matching") platform)
                          (Option.value ~default:(Home.bundles t.home) foreign));
                 })
      in
      let released (published : Published.t) platform =
        let downloaded why = Lwt.return_error (Fault.json { (Fault.coded Download_failed) with file = Some published.url; report = Some why }) in
        let mismatched () = Lwt.return_error (Fault.json { (Fault.coded Checksum_mismatch) with file = Some published.url }) in
        let fetched_here patience url =
          Duration.timeout patience ~late:(Error ("no answer in " ^ Duration.said patience))
            (Lwt.map (Result.map_error (fun (`Http (Integration.Http.Unreachable why)) -> why)) (Integration.Http.request Get url))
        in
        let* sums = fetched_here (Duration.of_seconds 30.) published.sums in
        let* listed =
          match sums with
          | Ok { status; body; _ } -> (
              match Status.kind status with Successful -> Lwt.return (`Listed body) | _ -> Lwt.return `Unpublished)
          | Error why -> (
              let* status, out, _ = run_remote connection (Printf.sprintf "curl -fsSL %s 2>/dev/null || wget -q -O - %s" (Filename.quote published.sums) (Filename.quote published.sums)) in
              match status with Exited 0 -> Lwt.return (`Listed out) | _ -> Lwt.return (`Unreachable why))
        in
        match listed with
        | `Unpublished -> kept `Release
        | `Unreachable why -> downloaded (published.sums ^ ": " ^ why)
        | `Listed sums -> (
            match Published.digest published sums with
            | None -> kept `Release
            | Some digest -> (
                let settled () =
                  let* again = probe connection in
                  match again with
                  | Ok { version = Some installed; manifest = Some manifest; _ } when String.equal installed Version.number ->
                      connection.host.installed <- Some (Bundle.build_of_manifest manifest);
                      Lwt.return_ok ()
                  | Ok _ -> mismatched ()
                  | Error error -> Lwt.return_error error
                in
                let work = Printf.sprintf "%s/versions/.release-%s" home (String.sub Digestif.SHA256.(to_hex (digest_string (connection.host.key ^ string_of_float (Unix.gettimeofday ())))) 0 12) in
                let installing (carried : Installing.carried) whole =
                  connection.joining <- Some (Installing { release = { version = Version.number; platform = Platform.said platform; carried }; moved = Option.map (fun whole -> { Joining.arrived = 0; whole = Some whole }) whole })
                in
                let watched running =
                  let rec poll () =
                    let* () = Duration.sleep (Duration.of_seconds 1.) in
                    let* status, out, _ = run_remote connection ("wc -c < " ^ Filename.quote (work ^ "/release.tar.gz") ^ " 2>/dev/null || true") in
                    (match (status, int_of_string_opt (String.trim out), connection.joining) with
                    | Exited 0, Some arrived, Some (Installing installing) ->
                        connection.joining <- Some (Installing { installing with moved = Some { arrived; whole = Option.bind installing.moved (fun (moved : Joining.moved) -> moved.whole) } })
                    | _ -> ());
                    poll ()
                  in
                  Lwt.pick [ running; poll () ]
                in
                let* headed = Duration.timeout (Duration.of_seconds 10.) ~late:None (Lwt.map Result.to_option (Integration.Http.request Head published.url)) in
                Lwt.finalize
                  (fun () ->
                    installing Fetched_there (Option.bind (Option.bind headed (fun headed -> Integration.Http.header headed "content-length")) int_of_string_opt);
                    connection.fetching <- Some work;
                    carried_on connection @@ fun () ->
                    let* status, out, err = watched (run_remote connection ("sh -c '" ^ Bundle.release_script ~home ~work ~published ~digest Fetched ^ "'")) in
                    match (status, Bundle.outcome out) with
                    | Exited 0, Some Installed -> settled ()
                    | Exited 0, Some Mismatched -> mismatched ()
                    | Exited 0, Some Unfetched -> (
                        installing Fetched_here None;
                        let* archive = fetched_here (Duration.of_seconds 600.) published.url in
                        match Result.map (fun ({ status; body; _ } : Integration.Http.response) -> (Status.kind status, status, body)) archive with
                        | Error why -> downloaded why
                        | Ok ((Informational | Redirection | Client_error | Server_error | Nonstandard), status, _) -> downloaded ("HTTP " ^ string_of_int (Status.code status))
                        | Ok (Successful, _, body) -> (
                            match Digestif.SHA256.(equal (digest_string body) (of_hex digest)) with
                            | false -> mismatched ()
                            | true -> (
                                let file = Filename.temp_file "teaide-release-" ".tar.gz" in
                                Out_channel.with_open_bin file (fun channel -> output_string channel body);
                                let whole = String.length body in
                                installing Fetched_here (Some whole);
                                let rec sent before =
                                  carried_on connection @@ fun () ->
                                  let* _, held, _ = run_remote connection (Bundle.arrived_script ~home ~digest) in
                                  let from = min whole (Option.value ~default:0 (int_of_string_opt (String.trim held))) in
                                  let* status, out, err =
                                    watched (fed connection ~script:(Bundle.release_script ~home ~work ~published ~digest (Piped { from; whole })) (Printf.sprintf "tail -c +%d %s" (from + 1) (Filename.quote file)))
                                  in
                                  match (status, Bundle.outcome out) with
                                  | Exited 0, Some Installed -> settled ()
                                  | Exited 0, Some Mismatched -> mismatched ()
                                  | _ when from > before -> sent from
                                  | _ -> failed status (out ^ err)
                                in
                                Lwt.finalize
                                  (fun () -> sent (-1))
                                  (fun () ->
                                    Sys.remove file;
                                    Lwt.return_unit))))
                    | _ -> failed status (out ^ err))
                  (fun () ->
                    connection.fetching <- None;
                    Lwt.return_unit)))
      in
      match (platform, Platform.local (), Bundle.local ~executable:t.executable) with
      | _, _, Error (`Bundle error) -> Lwt.return_error (Bundle.json_of_error error)
      | Ok remote, Ok local, Ok bundle when Platform.equal remote local -> (
          match remote_build with
          | Some build when build = bundle.build ->
              connection.host.installed <- Some build;
              Lwt.return_ok ()
          | Some _ | None -> upload (`Stage (Bundle.stage bundle)) bundle.build)
      | _, _, Ok _ -> (
          match (Option.bind foreign (fun file -> if Sys.file_exists file then Some file else None), platform, version) with
          | Some file, _, _ ->
              let channel = Unix.open_process_args_in "tar" [| "tar"; "-x"; "-O"; "-f"; file; "./MANIFEST" |] in
              let manifest = In_channel.input_all channel in
              ignore (Unix.close_process_in channel);
              let build = Bundle.build_of_manifest manifest in
              if Some build = remote_build then (
                connection.host.installed <- remote_build;
                Lwt.return_ok ())
              else upload (`Tar file) build
          | None, _, Some installed when String.equal installed Version.number -> kept `Build
          | None, Ok platform, _ -> Option.fold ~none:(kept `Build) ~some:(fun published -> released published platform) (Published.of_platform ~version:Version.number platform)
          | None, Error _, _ -> kept `Build))

and channel t connection number upgrade =
  let home = remote_home connection in
  let command =
    Printf.sprintf "exec $SHELL -l -c '%s'"
      (String.concat " "
         ([ "env" ] @ List.map (fun variable -> Remote_variable.name variable ^ "=" ^ Remote_variable.value variable) connection.host.remote.env @ [ "TEAIDE_HOME=" ^ home; home ^ "/current/bin/teaide"; "daemon"; "attach" ]))
  in
  let process = Lwt_process.open_process (program (Ssh.run connection.ssh command)) in
  let rec hello () =
    Lwt.bind (Lwt_io.read_line_opt process#stdout) (function
      | None -> Lwt.return_none
      | Some line -> (
          match Derived.parsed hello_of_json line with
          | Ok { hello } -> Lwt.return_some hello
          | Error (`Derived _) -> hello ()))
  in
  let* greeted = Duration.timeout (Duration.of_seconds 30.) ~late:None (hello ()) in
  match (greeted, Line.state connection.line) with
  | _, Closed _ ->
      process#terminate;
      carried_on connection Lwt.return_ok
  | None, _ ->
      process#terminate;
      Lwt.return_error (Fault.json { (Fault.coded Daemon_unreachable) with host = Some connection.host.key; report = Some "the remote daemon did not answer" })
  | Some { protocol; _ }, _ when protocol <> Some Control.version ->
      process#terminate;
      Lwt.return_error
        (Fault.json
           {
             (Fault.coded Binary_mismatch) with
             local_protocol = Some Control.version;
             remote_protocol = Some (Foreign (Option.fold ~none:`Null ~some:(fun protocol -> `Int protocol) protocol));
             host = Some connection.host.key;
           })
  | Some { build; _ }, _ when (match (upgrade, build, connection.host.installed) with `Upgrade, Some running, Some installed -> running <> installed | _ -> false) ->
      let* () =
        quietly (fun () ->
            Lwt.bind
              (Lwt_io.write_line process#stdin (Yojson.Safe.to_string (Control.envelope_to_json { id = "upgrade"; host = None; request = Stop Keep_cores })))
              (fun () -> Lwt_io.flush process#stdin))
      in
      let* () = Duration.timeout (Duration.of_seconds 5.) ~late:() (Lwt.map ignore process#status) in
      process#terminate;
      let* () = Duration.sleep (Duration.of_ms 500) in
      channel t connection number `Settled
  | Some _, _ ->
      let* () =
        Lwt_io.write_line process#stdin (Yojson.Basic.to_string (session_to_json { session = Line.session connection.line }))
      in
      let* () = Lwt_io.flush process#stdin in
      Hashtbl.replace connection.channels number process;
      step t connection (Line.Ready { channel = number });
      let rec listen () =
        Lwt.bind (Lwt_io.read_line_opt process#stdout) (function
          | None -> Lwt.return_unit
          | Some line ->
              Result.iter
                (fun ({ answered; outcome } : Control.answer) ->
                  Option.iter (fun id -> step t connection (Line.Answered { channel = number; id; response = outcome })) (int_of_string_opt answered))
                (Result.bind (try Ok (Yojson.Safe.from_string line) with Yojson.Json_error report -> Error (`Control (Control.Malformed report))) Control.answer_of_json);
              listen ())
      in
      Lwt.async (fun () ->
          let* () = quietly listen in
          process#terminate;
          Hashtbl.remove connection.channels number;
          step t connection (Line.Lost { channel = number });
          Lwt.return_unit);
      Lwt.return_ok ()

let let_go t connection ~why =
  connection.joining <- None;
  step t connection (Line.Abandoned (Error why));
  release connection

let ssh_socket host = "h" ^ String.sub Digestif.SHA256.(to_hex (digest_string host.key)) 0 6

let ask t host request =
  let session () = Digestif.SHA256.(to_hex (digest_string (Printf.sprintf "%s%f%d" host.key (Unix.gettimeofday ()) (Unix.getpid ())))) in
  let begun line =
    Option.iter release host.connection;
    t.connections <- t.connections + 1;
    let connection =
      {
        host;
        ssh = Ssh.make host.remote ~control:(Filename.concat t.home.run (Printf.sprintf "%s-%x" (ssh_socket host) t.connections));
        line;
        waiters = Hashtbl.create 8;
        channels = Hashtbl.create 1;
        master = None;
        forwards = [];
        forwarding = Lwt_mutex.create ();
        joining = None;
        fetching = None;
      }
    in
    host.connection <- Some connection;
    connection
  in
  let line, opening = Line.standing (Option.map (fun connection -> connection.line) host.connection) ~session in
  let connection = match (host.connection, opening) with Some connection, [] -> connection | (Some _ | None), _ -> begun line in
  let line, actions = Line.step line (Asked request) in
  connection.line <- line;
  let answer, resolver = Lwt.wait () in
  Hashtbl.replace connection.waiters (Line.asked line) resolver;
  perform t connection (opening @ actions);
  answer

let proxied host project =
  let forward connection port =
    Lwt_mutex.with_lock connection.forwarding @@ fun () ->
    match List.assoc_opt port connection.forwards with
    | Some path -> Lwt.return_ok path
    | None -> (
        let path = Printf.sprintf "%s.%d" connection.ssh.control port in
        (try Sys.remove path with Sys_error _ -> ());
        let* status = Lwt_process.exec ~stdout:`Dev_null ~stderr:`Dev_null (program (Ssh.forward connection.ssh ~local:path ~port)) in
        match status with
        | Unix.WEXITED 0 ->
            connection.forwards <- (port, path) :: connection.forwards;
            Lwt.return_ok path
        | _ -> Lwt.return_error "ssh did not forward the port") in
  let upstream id () =
    match (Hashtbl.find_opt host.proxies id, Option.map (fun connection -> (connection, Line.state connection.line)) host.connection) with
    | Some proxied, Some (connection, Up _) ->
        let rec connect again =
          let* path = forward connection proxied.port in
          match path with
          | Error problem -> Lwt.return_error problem
          | Ok path -> (
              let fd = Stream_socket.opened Unix.PF_UNIX in
              Lwt.catch
                (fun () -> Lwt.map (fun () -> Ok fd) (Lwt_unix.connect fd (Unix.ADDR_UNIX path)))
                (fun exn ->
                  let* () = quietly (fun () -> Lwt_unix.close fd) in
                  connection.forwards <- List.remove_assoc proxied.port connection.forwards;
                  match again with `Again -> connect `Once | `Once -> Lwt.return_error (report exn)))
        in
        connect `Again
    | _ -> Lwt.return_error "the host is not connected" in
  match project with
  | { id; port = Some port; token = Some token; _ } ->
      let* record =
        match Hashtbl.find_opt host.proxies id with
        | Some known ->
            known.port <- port;
            Lwt.return known
        | None ->
            let* proxy =
              Proxy.start ~upstream:(upstream id) ~remote:(fun () ->
                  Printf.sprintf "http://127.0.0.1:%d" (Option.fold ~none:port ~some:(fun known -> known.port) (Hashtbl.find_opt host.proxies id)))
            in
            let record = { proxy; port } in
            Hashtbl.replace host.proxies id record;
            Lwt.return record
      in
      Lwt.return { project with host = Some host.key; url = Some (Printf.sprintf "http://127.0.0.1:%d/?token=%s&host=%s" record.proxy.port token (Uri.pct_encode ~component:`Query_value host.key)) }
  | _ -> Lwt.return { project with host = Some host.key; url = None }

let host_of t text =
  match Hashtbl.find_opt t.hosts text with
  | Some host -> Some host
  | None ->
      Hashtbl.fold
        (fun _ host found ->
          match found with
          | Some _ -> found
          | None ->
              if Target.host_text host.remote.target = text || Target.to_string host.remote.target = text then Some host
              else Option.bind (Result.to_option (Target.parse text)) (fun target -> if Target.key target = host.key then Some host else None))
        t.hosts None

let made (remote : Cli.remote) = { remote; key = Target.key remote.target; proxies = Hashtbl.create 4; installed = None; connection = None }

let rec handle t (request : Control.request) =
  match request with
  | Status ->
      Lwt.return_ok
        (status_to_json
           {
             protocol = Control.version;
             version = Version.number;
             build = t.build;
             pid = Unix.getpid ();
             home = t.home.root;
             platform = Result.fold ~ok:Platform.to_string ~error:(fun (`Platform error) -> Platform.explained error) (Platform.local ());
             projects = List.length (Registry.entries t.registry);
             hosts = Hashtbl.length t.hosts;
           }
          :> Yojson.Safe.t)
  | Projects ->
      Lwt.return_ok
        (listed_to_json { projects = List.map (fun (entry : Registry.entry) -> describe t (project_of t entry)) (Registry.entries t.registry) } :> Yojson.Safe.t)
  | Open { folder } -> (
      match Registry.Folder.resolve folder with
      | Error (`Folder error) -> Lwt.return_error (Registry.Folder.json_of_error error)
      | Ok folder -> (
          let registry, opened = Registry.open_ t.registry folder in
          t.registry <- registry;
          let gone = Hashtbl.fold (fun id project gone -> match Registry.find t.registry id with None -> project :: gone | Some _ -> gone) t.projects [] in
          List.iter
            (fun project ->
              Hashtbl.remove t.projects project.id;
              Lwt.async (fun () -> halt t project))
            gone;
          let entry, how =
            match opened with
            | Added entry -> (entry, "added")
            | Known entry -> (entry, "known")
            | Moved { entry; _ } -> (entry, "moved")
            | Replaced { entry; _ } -> (entry, "replaced")
          in
          let project = project_of t entry in
          (match project.core with
          | Failed _ ->
              project.restarts <- [];
              project.core <- Ended
          | Awaiting _ | Starting _ | Running _ | Resting _ | Ended -> ());
          save t;
          let* ready = running t project in
          match ready with
          | Error error -> Lwt.return_error error
          | Ok _ -> Lwt.return_ok (opened_to_json { project = describe t project; opened = how } :> Yojson.Safe.t)))
  | Close { project } -> (
      match locate t project with
      | None -> Lwt.return_ok (closed_to_json { project; was = "not_open" } :> Yojson.Safe.t)
      | Some found ->
          let over = halt t found in
          let registry, _ = Registry.close t.registry found.id in
          t.registry <- registry;
          Hashtbl.remove t.projects found.id;
          save t;
          let* () = over in
          save t;
          Lwt.return_ok (closed_to_json { project = found.id; was = "open" } :> Yojson.Safe.t))
  | Call { project; integration; tool; arguments } ->
      Option.fold
        ~none:(Lwt.return_error (Fault.json { (Fault.coded Unknown_project) with project = Some project }))
        ~some:(fun found -> on_core t found (fun wire -> Wire.call wire ~integration ~tool arguments))
        (locate t project)
  | Command { project; command } ->
      Option.fold
        ~none:(Lwt.return_error (Fault.json { (Fault.coded Unknown_project) with project = Some project }))
        ~some:(fun found -> on_core t found (fun wire -> Lwt_result.map (fun () -> (sent_to_json { sent = true } :> Yojson.Safe.t)) (Wire.command wire command)))
        (locate t project)
  | Hosts -> Lwt.return_ok (hosts_to_json { hosts = Hashtbl.fold (fun _ host known -> described host :: known) t.hosts [] } :> Yojson.Safe.t)
  | Connect remote -> (
      let key = Target.key remote.target in
      let host =
        match Hashtbl.find_opt t.hosts key with
        | Some known ->
            (match Option.map (fun connection -> Line.state connection.line) known.connection with
            | Some (Up _ | Down _ | Dialing _) -> ()
            | Some (Closed _) | None -> known.remote <- remote);
            known
        | None ->
            let fresh = made remote in
            Hashtbl.replace t.hosts key fresh;
            fresh
      in
      save t;
      let patience = Duration.of_seconds 120. in
      let* answered =
        Duration.timeout patience
          ~late:(Error (Fault.json { (Fault.coded Host_unreachable) with host = Some key; report = Some ("no connection in " ^ Duration.said patience) }))
          (ask t host Status)
      in
      match answered with
      | Ok remote_status -> Lwt.return_ok (reached_to_json { host = described host; remote = Derived.Foreign.taken remote_status } :> Yojson.Safe.t)
      | Error error -> Lwt.return_error error)
  | Disconnect { host = text } -> (
      match host_of t text with
      | None -> Lwt.return_error (Fault.json { (Fault.coded Unknown_host) with host = Some text })
      | Some host ->
          let stops = Hashtbl.fold (fun _ proxied stops -> proxied.proxy.stop :: stops) host.proxies [] in
          Hashtbl.reset host.proxies;
          let let_go connection =
            host.connection <- None;
            let+ () =
              Option.fold ~none:Lwt.return_unit
                ~some:(fun work ->
                  quietly (fun () -> Lwt.map ignore (run_remote connection (Printf.sprintf "kill -TERM $(cat %s/pid 2>/dev/null) 2>/dev/null; rm -rf %s" (Filename.quote work) (Filename.quote work)))))
                connection.fetching
            in
            let_go t connection ~why:(Fault.json { (Fault.coded Disconnected) with host = Some host.key })
          in
          let* () = Option.fold ~none:Lwt.return_unit ~some:let_go host.connection in
          let* () = Lwt_list.iter_p (fun stop -> stop ()) stops in
          Lwt.return_ok (machine_to_json (described host) :> Yojson.Safe.t))
  | Files { folder; asked } -> Lwt.map (fun response -> Ok (Files.response_to_json response)) (Files.answered ~folder asked)
  | Surroundings { under } ->
      Lwt.map
        (Result.fold ~ok:(fun found -> Ok (Surroundings.to_json found :> Yojson.Safe.t)) ~error:(fun (`Surroundings (Surroundings.Unreadable path)) -> Error (Registry.Folder.json_of_error (Registry.Folder.Missing path))))
        (Surroundings.read ~under)
  | Stop cores ->
      Lwt.async (fun () -> shutdown t cores);
      Lwt.return_ok (stopping_to_json { stopping = (match cores with End_cores -> "with its cores" | Keep_cores -> "leaving its cores running") } :> Yojson.Safe.t)

and shutdown t cores =
  match t.phase with
  | Stopping -> Lwt.return_unit
  | Serving ->
      t.phase <- Stopping;
      (try Sys.remove (Home.socket t.home) with Sys_error _ -> ());
      let* () = Duration.sleep (Duration.of_ms 50) in
      let halted project =
        match (cores, project.core) with
        | Cli.Keep_cores, (Running _ | Resting _ | Failed _ | Ended) -> Lwt.return_unit
        | Keep_cores, (Awaiting _ | Starting _) | End_cores, _ -> halt t project
      in
      let* () = Lwt.join (Hashtbl.fold (fun _ project halts -> halted project :: halts) t.projects []) in
      let* () = Lwt.join (List.map (fun { over; _ } -> over) t.leaving) in
      Hashtbl.iter
        (fun _ host ->
          Option.iter (fun connection -> let_go t connection ~why:(Fault.json { (Fault.coded Daemon_unreachable) with report = Some "the daemon is stopping" })) host.connection)
        t.hosts;
      save t;
      Lwt.wakeup_later t.stopped ();
      Lwt.return_unit

let kept_cores home =
  List.filter_map
    (fun (id, core) -> Option.map (fun (kept : kept) -> (id, kept)) (Result.to_option (Derived.Foreign.read kept_of_json core)))
    (match Yojson.Safe.from_file (Home.cores home) with
    | exception (Sys_error _ | Yojson.Json_error _) -> []
    | json -> Result.fold ~ok:(fun (Derived.Keyed.Keyed cores) -> cores) ~error:(fun (`Derived _) -> []) (Derived.read (Derived.Keyed.of_json Derived.Foreign.of_json) json))

let locked home = Unix.openfile (Filename.concat home.Home.run "daemon.lock") [ Unix.O_RDWR; O_CREAT; O_CLOEXEC ] 0o600

let stop home cores =
  let lock = locked home and pause = Duration.of_ms 50 in
  let rec free () = match Unix.lockf lock Unix.F_TEST 0 with () -> Lwt.return_unit | exception Unix.Unix_error _ -> Lwt.bind (Duration.sleep pause) free in
  let* answered = Client.prompt ~socket:(Home.socket home) (Stop cores) in
  let+ () = match answered with Ok _ -> Duration.timeout (Duration.of_seconds 15.) ~late:() (free ()) | Error _ -> Lwt.return_unit in
  Unix.close lock;
  answered

let run home ~executable =
  let socket = Home.socket home in
  let lock = locked home in
  let until = Unix.gettimeofday () +. 15. and pause = Duration.of_ms 100 in
  let rec taken () =
    match Unix.lockf lock Unix.F_TLOCK 0 with
    | () -> Lwt.return `Ours
    | exception Unix.Unix_error ((EAGAIN | EACCES), _, _) -> (
        let* answered = Client.prompt ~socket Status in
        match answered with
        | Error _ when Unix.gettimeofday () < until -> Lwt.bind (Duration.sleep pause) taken
        | Ok _ | Error _ -> Lwt.return `Another)
  in
  let* lock = taken () in
  match lock with
  | `Another ->
      prerr_endline ("teaide: a daemon already runs on " ^ socket);
      Lwt.return_unit
  | `Ours ->
      (try Sys.remove socket with Sys_error _ -> ());
      let read path = match Yojson.Safe.from_file path with json -> Some json | exception (Sys_error _ | Yojson.Json_error _) -> None in
      let registry = Registry.saved (Home.registry home) in
      let ended, stopped = Lwt.wait () in
      let t =
        {
          home;
          executable;
          www = Option.value ~default:"" (Bundle.folder ~executable Shell);
          build = Result.to_option (Result.map (fun (bundle : Bundle.t) -> bundle.build) (Bundle.local ~executable));
          registry;
          projects = Hashtbl.create 8;
          leaving = [];
          phase = Serving;
          hosts = Hashtbl.create 4;
          connections = 0;
          seen = Hashtbl.create 64;
          order = Queue.create ();
          stopped;
          ended;
          looking = Option.value ~default:(Duration.of_seconds 30.) (Option.map Duration.of_ms (Option.bind (Sys.getenv_opt "TEAIDE_REST_LOOK_MS") int_of_string_opt));
        }
      in
      let ended_left pid = Option.fold ~none:Lwt.return_unit ~some:Takeover.terminated (Takeover.of_process ~pid Core) in
      let adopt project (kept : kept) =
        let* connected =
          match (living kept.pid, kept.port, kept.token) with
          | `Alive, Some port, Some token ->
              Lwt.map
                (Result.map (fun wire -> (wire, port, token)))
                (Duration.timeout Resting.Standing.patience ~late:(Error (`Wire Wire.Closed)) (Wire.connect ~heard:ignore ~port ~token))
          | (`Alive | `Gone), (Some _ | None), (Some _ | None) -> Lwt.return_error (`Wire Wire.Closed)
        in
        match connected with
        | Error (`Wire _) ->
            let+ () = ended_left kept.pid in
            launch t project
        | Ok (wire, port, token) ->
            let parent = Adopted kept.pid in
            project.core <- Running { parent; port; token };
            wired t project ~port ~token wire;
            let rec watch () =
              let* () = Duration.sleep (Duration.of_seconds 2.) in
              match living kept.pid with `Alive -> watch () | `Gone -> exited t project parent
            in
            Lwt.async watch;
            Lwt.return_unit
      in
      let dispatch ?host request =
        match host with
        | None | Some "local" -> handle t request
        | Some text -> (
            match host_of t text with
            | None -> Lwt.return_error (Fault.json { (Fault.coded Unknown_host) with host = Some text })
            | Some host when (match (request, Option.map (fun connection -> Line.state connection.line) host.connection) with Files _, Some (Up _) -> false | Files _, _ -> true | _ -> false) ->
                Lwt.return_error (offline_to_json { code = Host_offline; host = described host } :> Yojson.Safe.t)
            | Some host -> (
                let* answer = ask t host request in
                match (request, answer) with
                | Open _, Ok json -> (
                    match Derived.read opened_of_json json with
                    | Ok opened ->
                        let* project = proxied host opened.project in
                        Lwt.return_ok (opened_to_json { opened with project } :> Yojson.Safe.t)
                    | Error (`Derived _) -> Lwt.return answer)
                | Projects, Ok json -> (
                    match Derived.read listed_of_json json with
                    | Ok { projects } ->
                        let* projects =
                          Lwt_list.map_s
                            (fun (project : told) ->
                              match Hashtbl.mem host.proxies project.id with
                              | true -> proxied host project
                              | false -> Lwt.return { project with host = Some host.key; url = None })
                            projects
                        in
                        Lwt.return_ok (listed_to_json { projects } :> Yojson.Safe.t)
                    | Error (`Derived _) -> Lwt.return answer)
                | _ -> Lwt.return answer)) in
      let serve fd =
        let input = Lwt_io.of_fd ~mode:Lwt_io.input fd and output = Lwt_io.of_fd ~mode:Lwt_io.output fd in
        let session = ref None and owing = ref Owing.fresh in
        let over, finish = Lwt.wait () in
        let step event =
          let next, verdict = Owing.step !owing event in
          owing := next;
          match verdict with Close -> Lwt.wakeup_later finish () | Keep -> ()
        in
        let answering answer =
          step Asked;
          Lwt.async (fun () -> Lwt.finalize answer (fun () -> Lwt.return (step Answered)))
        in
        let send json =
          quietly (fun () -> Lwt_io.atomic (fun output -> Lwt.bind (Lwt_io.write_line output (Yojson.Safe.to_string json)) (fun () -> Lwt_io.flush output)) output)
        in
        let deduped (envelope : Control.envelope) run =
          match !session with
          | None -> run ()
          | Some session -> (
              let key = session ^ "/" ^ envelope.id in
              match Hashtbl.find_opt t.seen key with
              | Some answer -> answer
              | None ->
                  let answer = run () in
                  Hashtbl.replace t.seen key answer;
                  Queue.push key t.order;
                  if Queue.length t.order > 4096 then Hashtbl.remove t.seen (Queue.pop t.order);
                  answer)
        in
        let* () =
          send (hello_to_json { hello = { protocol = Some Control.version; build = t.build; pid = Some (Unix.getpid ()) } } :> Yojson.Safe.t)
        in
        let rec listen () =
          Lwt.bind (Lwt_io.read_line_opt input) (function
            | None ->
                step Hung_up;
                over
            | Some line ->
                (match Yojson.Safe.from_string line with
                | exception Yojson.Json_error report -> answering (fun () -> send (Fault.json { (Fault.coded Bad_request) with report = Some report }))
                | json -> (
                    match (Derived.read session_of_json json, Control.envelope_of_json json) with
                    | Ok { session = given }, _ -> session := Some given
                    | Error (`Derived _), Error (`Control (Control.Malformed report)) ->
                        answering (fun () ->
                            send
                              (Control.answer_to_json
                                 { answered = Option.value ~default:"" (Option.bind (Result.to_option (Derived.read named_of_json json)) (fun ({ id } : named) -> id)); outcome = Error (Fault.json { (Fault.coded Bad_request) with report = Some report }) }))
                    | Error (`Derived _), Ok envelope ->
                        answering (fun () ->
                            let* outcome =
                              deduped envelope (fun () ->
                                  Lwt.catch
                                    (fun () -> dispatch ?host:envelope.host envelope.request)
                                    (fun exn -> Lwt.return_error (Fault.json { (Fault.coded Daemon_failed) with report = Some (report exn) })))
                            in
                            send (Control.answer_to_json { answered = envelope.id; outcome }))));
                listen ())
        in
        Lwt.finalize (fun () -> quietly listen) (fun () -> quietly (fun () -> Lwt_unix.close fd)) in
      List.iter
        (fun json ->
          match Control.envelope_of_json json with
          | Ok { request = Connect remote; _ } -> Hashtbl.replace t.hosts (Target.key remote.target) (made remote)
          | Ok _ | Error (`Control _) -> ())
        (match read (Home.hosts home) with Some (`List hosts) -> hosts | _ -> []);
      Hashtbl.iter
        (fun _ host ->
          List.iter
            (fun left ->
              let control = Filename.concat home.run left in
              Lwt.async (fun () ->
                  let* () = quietly (fun () -> Lwt.map ignore (Lwt_process.exec ~stdout:`Dev_null ~stderr:`Dev_null (program (Ssh.exit (Ssh.make host.remote ~control))))) in
                  Lwt.return (try Sys.remove control with Sys_error _ -> ())))
            (List.filter (String.starts_with ~prefix:(ssh_socket host)) (Array.to_list (Sys.readdir home.run))))
        t.hosts;
      let listener = Stream_socket.opened Unix.PF_UNIX in
      let* () = Lwt_unix.bind listener (Unix.ADDR_UNIX socket) in
      Unix.chmod socket 0o600;
      Lwt_unix.listen listener 64;
      let cores = kept_cores home in
      let* () =
        Lwt_list.iter_p
          (fun (entry : Registry.entry) ->
            let project = project_of t entry in
            match List.assoc_opt entry.id cores with Some kept -> adopt project kept | None -> Lwt.return (launch t project))
          (Registry.entries registry)
      in
      let* () = Lwt_list.iter_p (fun (id, (kept : kept)) -> match Registry.find registry id with None -> ended_left kept.pid | Some _ -> Lwt.return_unit) cores in
      save t;
      List.iter
        (fun signal -> ignore (Lwt_unix.on_signal signal (fun _ -> Lwt.async (fun () -> shutdown t End_cores))))
        [ Sys.sigterm; Sys.sigint ];
      Lwt.async Children.collected;
      Option.iter (fun owner -> Lwt.async (fun () -> Lwt.bind (Lifetime.ended owner) (fun () -> shutdown t End_cores))) (Lifetime.given ());
      let rec accept () = Lwt.bind (Stream_socket.accepted listener) (fun (fd, _) -> Lwt.async (fun () -> serve fd); accept ()) in
      Lwt.async (fun () -> quietly accept);
      t.ended

let start home ~executable =
  let socket = Home.socket home in
  let* existing = Client.prompt ~socket Status in
  let ours = Result.to_option (Result.map (fun (bundle : Bundle.t) -> bundle.build) (Bundle.local ~executable)) in
  let older =
    Option.bind (Result.to_option existing) (fun status ->
        Option.bind (Result.to_option (Derived.read status_of_json status)) (fun (running : status) ->
            match Takeover.compared ~ours ~theirs:running.build with
            | Other -> Takeover.of_process ~pid:running.pid Daemon
            | Same | Unknown -> None))
  in
  let* existing =
    Option.fold ~none:(Lwt.return existing)
      ~some:(fun daemon ->
        let cores = List.filter_map (fun (_, (kept : kept)) -> Takeover.of_process ~pid:kept.pid Core) (kept_cores home) in
        prerr_endline "teaide: a TeaIDE daemon from another build runs in this home; this one takes over";
        let* _ = Client.prompt ~socket (Stop End_cores) in
        let* () = Takeover.ended daemon in
        let* () = Lwt_list.iter_p Takeover.terminated cores in
        Lwt.return_error (Client.unreachable "the daemon of another build stopped"))
      older
  in
  match existing with
  | Ok status -> Lwt.return_ok status
  | Error _ ->
      let detached () =
        ignore (Unix.setsid ());
        match Unix.fork () with
        | 0 ->
            let log = Unix.openfile (Filename.concat (Home.logs home) "daemon.log") [ Unix.O_WRONLY; O_CREAT; O_APPEND; O_CLOEXEC ] 0o600 in
            let null = Unix.openfile "/dev/null" [ Unix.O_RDONLY; O_CLOEXEC ] 0 in
            Unix.dup2 null Unix.stdin;
            Unix.dup2 log Unix.stdout;
            Unix.dup2 log Unix.stderr;
            Unix.execv executable [| executable; "daemon"; "run" |]
        | _ -> Unix._exit 0
      in
      let* () = match Unix.fork () with 0 -> ( try detached () with _ -> Unix._exit 127) | child -> Lwt.map ignore (Lwt_unix.waitpid [] child) in
      let until = Unix.gettimeofday () +. 20. and pause = Duration.of_ms 100 in
      let rec poll () =
        let* answered = Client.prompt ~socket Status in
        match answered with
        | Ok status -> Lwt.return_ok status
        | Error _ when Unix.gettimeofday () < until ->
            let* () = Duration.sleep pause in
            poll ()
        | Error error -> Lwt.return_error error
      in
      poll ()

let attach home ~executable =
  let* started = start home ~executable in
  match started with
  | Error error ->
      print_endline (Yojson.Basic.to_string (failed_to_json { error = Derived.Foreign.taken error }));
      Lwt.return_unit
  | Ok _ ->
      let fd = Stream_socket.opened Unix.PF_UNIX in
      let* () = Lwt_unix.connect fd (Unix.ADDR_UNIX (Home.socket home)) in
      let input = Lwt_io.of_fd ~mode:Lwt_io.input fd and output = Lwt_io.of_fd ~mode:Lwt_io.output fd in
      let rec pump from into =
        let* line = Lwt_io.read_line_opt from in
        match line with
        | None -> Lwt.return_unit
        | Some line ->
            let* () = Lwt_io.write_line into line in
            let* () = Lwt_io.flush into in
            pump from into
      in
      let asking () =
        let* () = quietly (fun () -> pump Lwt_io.stdin output) in
        let* () = quietly (fun () -> Lwt.return (Lwt_unix.shutdown fd Unix.SHUTDOWN_SEND)) in
        fst (Lwt.task ())
      in
      Lwt.pick [ asking (); quietly (fun () -> pump input Lwt_io.stdout) ]
