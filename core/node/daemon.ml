open Lwt.Syntax

(** How a running core was started: by this daemon, or by an earlier one that left it running. *)
type parent = Spawned of Lwt_process.process_in | Adopted of int

(** Where a project's core stands. *)
type core =
  | Starting of unit Lwt.t  (** Resolves once it runs or has failed. *)
  | Running of { parent : parent; port : int; token : string }
  | Failed of string
  | Ended

type project = { id : string; mutable core : core; mutable wire : Wire.t option; mutable restarts : float list }

(** A loopback proxy for one remote project, and where that project's core listens now. *)
type proxied = { proxy : Proxy.t; mutable port : int }

type host = {
  remote : Cli.remote;
  key : string;
  ssh : Ssh.t;
  session : string;
  mutable link : (Control.request, (Yojson.Safe.t, Yojson.Safe.t) result) Link.t option;  (** [None] while idle. *)
  waiters : (int, (Yojson.Safe.t, Yojson.Safe.t) result Lwt.u) Hashtbl.t;
  mutable channel : Lwt_process.process option;
  mutable master : Lwt_process.process_full option;
  mutable forwards : (int * string) list;  (** Remote ports forwarded through the current master, and their sockets. *)
  forwarding : Lwt_mutex.t;  (** One forward is set up at a time, so two connections never race for one socket. *)
  proxies : (string, proxied) Hashtbl.t;
  mutable installed : string option;  (** The remote build this daemon installed or found. *)
}

type t = {
  home : Home.t;
  executable : string;
  www : string;
  build : string option;
  mutable registry : Registry.t;
  projects : (string, project) Hashtbl.t;
  hosts : (string, host) Hashtbl.t;
  seen : (string, (Yojson.Safe.t, Yojson.Safe.t) result Lwt.t) Hashtbl.t;
  order : string Queue.t;
  stopped : unit Lwt.u;
  ended : unit Lwt.t;
}

let quietly f = Lwt.catch f (fun _ -> Lwt.return_unit)
let report exn = match exn with Unix.Unix_error (code, _, _) -> Unix.error_message code | other -> Printexc.to_string other

let write path json =
  let temporary = path ^ ".tmp" in
  Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_trunc ] 0o600 temporary (fun channel ->
      output_string channel (Yojson.Safe.pretty_to_string json));
  Unix.rename temporary path

let save t =
  write (Home.registry t.home) (Registry.to_json t.registry);
  write (Home.cores t.home)
    (`Assoc
      (Hashtbl.fold
         (fun id project known ->
           match project.core with
           | Running { parent; port; token } ->
               (id, `Assoc [ ("pid", `Int (match parent with Spawned process -> process#pid | Adopted pid -> pid)); ("port", `Int port); ("token", `String token) ])
               :: known
           | Starting _ | Failed _ | Ended -> known)
         t.projects []));
  write (Home.hosts t.home)
    (`List (Hashtbl.fold (fun _ host known -> Control.envelope_to_json { id = host.key; host = None; request = Connect host.remote } :: known) t.hosts []))

let living pid = match Unix.kill pid 0 with () -> `Alive | exception Unix.Unix_error _ -> `Gone
let rec launch t (project : project) =
  let tail path = match In_channel.with_open_bin path In_channel.input_all with text -> String.sub text (max 0 (String.length text - 600)) (min 600 (String.length text)) | exception Sys_error _ -> "" in
  Option.iter
    (fun (entry : Registry.entry) ->
      let settled, settle = Lwt.wait () in
      let starting = Starting settled in
      project.core <- starting;
      Lwt.async (fun () ->
          let logged = Filename.concat (Home.logs t.home) (project.id ^ ".log") in
          let log = Unix.openfile logged [ Unix.O_WRONLY; O_CREAT; O_APPEND ] 0o600 in
          let ours variable = List.exists (fun prefix -> String.starts_with ~prefix variable) [ "TEAIDE_DAEMON_SOCKET="; "TEAIDE_PROJECT_ID=" ] in
          let env =
            Array.of_list
              (("TEAIDE_DAEMON_SOCKET=" ^ Home.socket t.home)
              :: ("TEAIDE_PROJECT_ID=" ^ project.id)
              :: List.filter (fun variable -> not (ours variable)) (Array.to_list (Unix.environment ())))
          in
          let process =
            Lwt_process.open_process_in ~env ~stderr:(`FD_move log) (t.executable, [| t.executable; "core"; "--shell"; t.www; entry.folder.real |])
          in
          let pattern = Re.compile (Re.Perl.re "TeaIDE: http://127\\.0\\.0\\.1:([0-9]+)/\\?token=([0-9a-f]+)") in
          let rec first () =
            Lwt.bind (Lwt_io.read_line_opt process#stdout) (function
              | None -> Lwt.return_none
              | Some line -> (
                  match Re.exec_opt pattern line with
                  | Some found -> Lwt.return_some (int_of_string (Re.Group.get found 1), Re.Group.get found 2)
                  | None -> first ()))
          in
          let* started = Lwt.pick [ first (); Lwt.map (fun () -> None) (Lwt_unix.sleep 120.) ] in
          match (started, project.core) with
          | Some (port, token), Starting current when current == settled ->
              let parent = Spawned process in
              project.core <- Running { parent; port; token };
              save t;
              Lwt.wakeup_later settle ();
              Lwt.async (fun () -> quietly (fun () -> Lwt.map ignore (Lwt_io.read process#stdout)));
              let* _ = process#status in
              exited t project parent
          | Some _, _ ->
              process#terminate;
              Lwt.wakeup_later settle ();
              Lwt.return_unit
          | None, _ ->
              process#terminate;
              project.core <- Failed ("the core did not start; its log ends with: " ^ tail logged);
              save t;
              Lwt.wakeup_later settle ();
              Lwt.return_unit))
    (Registry.find t.registry project.id)

and exited t project parent =
  match project.core with
  | Running { parent = current; _ }
    when match (current, parent) with Spawned a, Spawned b -> a == b | Adopted a, Adopted b -> a = b | _ -> false ->
      project.wire <- None;
      let now = Unix.gettimeofday () in
      project.restarts <- List.filter (fun at -> now -. at < 600.) project.restarts;
      if List.length project.restarts >= 5 then (
        project.core <- Failed "the core exited five times in ten minutes";
        save t;
        Lwt.return_unit)
      else (
        project.restarts <- now :: project.restarts;
        project.core <- Ended;
        save t;
        let* () = Lwt_unix.sleep 1. in
        (match (project.core, Registry.find t.registry project.id) with Ended, Some _ -> launch t project | _ -> ());
        Lwt.return_unit)
  | Running _ | Starting _ | Failed _ | Ended -> Lwt.return_unit

let halt project =
  let previous = project.core in
  project.core <- Ended;
  let* () = Option.fold ~none:Lwt.return_unit ~some:Wire.close project.wire in
  project.wire <- None;
  match previous with
  | Running { parent = Spawned process; _ } ->
      process#kill Sys.sigterm;
      let* ended = Lwt.pick [ Lwt.map (fun _ -> `Ended) process#status; Lwt.map (fun () -> `Lingering) (Lwt_unix.sleep 5.) ] in
      (match ended with `Lingering -> process#kill Sys.sigkill | `Ended -> ());
      Lwt.return_unit
  | Running { parent = Adopted pid; _ } ->
      (try Unix.kill pid Sys.sigterm with Unix.Unix_error _ -> ());
      Lwt.return_unit
  | Starting _ | Failed _ | Ended -> Lwt.return_unit

let rec running t project =
  match project.core with
  | Running { port; token; _ } -> Lwt.return_ok (port, token)
  | Starting settled -> (
      let* () = Lwt.pick [ settled; Lwt_unix.sleep 120. ] in
      match project.core with
      | Running { port; token; _ } -> Lwt.return_ok (port, token)
      | Failed problem -> Lwt.return_error (Control.failure "core_failed" [ ("project", `String project.id); ("report", `String problem) ])
      | Starting _ | Ended -> Lwt.return_error (Control.failure "core_failed" [ ("project", `String project.id); ("report", `String "it did not start") ]))
  | Ended ->
      launch t project;
      running t project
  | Failed problem -> Lwt.return_error (Control.failure "core_failed" [ ("project", `String project.id); ("report", `String problem) ])

let describe t project =
  let path = Option.fold ~none:`Null ~some:(fun (entry : Registry.entry) -> `String entry.folder.real) (Registry.find t.registry project.id) in
  `Assoc
    ([ ("id", `String project.id); ("path", path) ]
    @
    match project.core with
    | Running { parent; port; token } ->
        [
          ("state", `String "running");
          ("port", `Int port);
          ("token", `String token);
          ("url", `String (Printf.sprintf "http://127.0.0.1:%d/?token=%s" port token));
          ("pid", `Int (match parent with Spawned process -> process#pid | Adopted pid -> pid));
        ]
    | Starting _ -> [ ("state", `String "starting") ]
    | Failed problem -> [ ("state", `String "failed"); ("error", `String problem) ]
    | Ended -> [ ("state", `String "stopped") ])

let project_of t id =
  match Hashtbl.find_opt t.projects id with
  | Some project -> project
  | None ->
      let project = { id; core = Ended; wire = None; restarts = [] } in
      Hashtbl.replace t.projects id project;
      project

let locate t text =
  Option.map
    (fun (entry : Registry.entry) -> project_of t entry.id)
    (match Registry.find t.registry text with
    | Some entry -> Some entry
    | None ->
        Option.bind (Result.to_option (Registry.Folder.resolve text)) (fun (folder : Registry.Folder.t) ->
            List.find_opt
              (fun (entry : Registry.entry) -> entry.folder.device = folder.device && entry.folder.inode = folder.inode)
              (Registry.entries t.registry)))

let on_core t project act =
  let* ready = running t project in
  match ready with
  | Error error -> Lwt.return_error error
  | Ok (port, token) ->
      let connected () =
        match project.wire with
        | Some wire when Lwt.is_sleeping (Wire.closed wire) -> Lwt.return_ok wire
        | Some _ | None -> (
            let* opened = Wire.connect ~heard:ignore ~port ~token in
            match opened with
            | Ok wire ->
                project.wire <- Some wire;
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
            | Error (`Refused problem), _ -> Lwt.return_error (Control.failure "tool_refused" [ ("problem", problem) ])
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
  let state =
    match Option.map Link.state host.link with
    | None -> [ ("state", `String "idle") ]
    | Some Up -> [ ("state", `String "connected") ]
    | Some (Down { attempt = 0 } | Dialing { attempt = 0 }) -> [ ("state", `String "connecting") ]
    | Some (Down { attempt } | Dialing { attempt }) -> [ ("state", `String "reconnecting"); ("attempt", `Int attempt) ]
    | Some (Closed (Error error)) -> [ ("state", `String "failed"); ("error", error) ]
    | Some (Closed (Ok _)) -> [ ("state", `String "failed") ] in
  `Assoc
    ([ ("id", `String host.key); ("target", `String (Target.to_string host.remote.target)); ("name", `String (Target.host_text host.remote.target)) ]
    @ state
    @ [
        ("build", Option.fold ~none:`Null ~some:(fun build -> `String build) host.installed);
        ("projects", `List (Hashtbl.fold (fun id proxied known -> `Assoc [ ("id", `String id); ("local_port", `Int proxied.proxy.port) ] :: known) host.proxies []));
      ])

let rec perform t host actions =
  List.iter
    (function
      | Link.Transmit { id; request } ->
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
            host.channel
      | Deliver { id; response } ->
          Option.iter
            (fun resolver ->
              Hashtbl.remove host.waiters id;
              Lwt.wakeup_later resolver response)
            (Hashtbl.find_opt host.waiters id)
      | Dial { after; _ } ->
          Lwt.async (fun () ->
              let* () = Lwt_unix.sleep after in
              match Option.map Link.state host.link with
              | Some (Down _) ->
                  step t host Link.Dialed;
                  dial t host
              | Some (Dialing _ | Up | Closed _) | None -> Lwt.return_unit))
    actions

and step t host event =
  Option.iter
    (fun link ->
      let link, actions = Link.step link event in
      host.link <- Some link;
      perform t host actions)
    host.link

and dial t host =
  let fail error =
    host.forwards <- [];
    match Control.code error with
    | "host_key_unknown" | "host_key_changed" | "auth_failed" | "binary_mismatch" | "install_failed" | "checksum_mismatch" | "build_incomplete" ->
        step t host (Link.Abandoned (Error error))
    | _ -> step t host Link.Dropped
  in
  Lwt.catch
    (fun () ->
      let* mastered = master host in
      match mastered with
      | Error error -> Lwt.return (fail error)
      | Ok () -> (
          let* installed = install t host in
          match installed with
          | Error error -> Lwt.return (fail error)
          | Ok () -> (
              let* opened = channel t host `Upgrade in
              match opened with
              | Error error -> Lwt.return (fail error)
              | Ok () ->
                  step t host Link.Opened;
                  Lwt.return_unit)))
    (fun exn -> Lwt.return (fail (Control.failure "ssh_failed" [ ("report", `String (report exn)) ])))

and master host =
  let check () = Lwt.map (function Unix.WEXITED 0 -> `Up | _ -> `Down) (Lwt_process.exec ~stdout:`Dev_null ~stderr:`Dev_null (program (Ssh.check host.ssh))) in
  let* now = check () in
  match now with
  | `Up -> Lwt.return_ok ()
  | `Down ->
      (try Sys.remove host.ssh.control with Sys_error _ -> ());
      let process = Lwt_process.open_process_full (program (Ssh.master host.ssh)) in
      host.master <- Some process;
      let* () = quietly (fun () -> Lwt_io.close process#stdin) in
      let errors = Buffer.create 256 in
      let reading =
        quietly (fun () ->
            let rec more () = Lwt.bind (Lwt_io.read_line_opt process#stderr) (function None -> Lwt.return_unit | Some line -> Buffer.add_string errors (line ^ "\n"); more ()) in
            more ())
      in
      Lwt.async (fun () ->
          let* _ = process#status in
          (match host.master with Some current when current == process -> host.master <- None | Some _ | None -> ());
          Option.iter (fun (channel : Lwt_process.process) -> channel#terminate) host.channel;
          Lwt.return_unit);
      let rec wait waited =
        match Lwt.state process#status with
        | Lwt.Return status ->
            let* () = reading in
            let code = match status with Unix.WEXITED code -> code | WSIGNALED signal | WSTOPPED signal -> 128 + signal in
            Lwt.return_error (Ssh.json_of_error (Ssh.classify host.ssh ~status:code (Buffer.contents errors)))
        | Lwt.Fail exn -> Lwt.return_error (Control.failure "ssh_failed" [ ("report", `String (report exn)) ])
        | Lwt.Sleep -> (
            let* up = check () in
            match up with
            | `Up -> Lwt.return_ok ()
            | `Down when waited > 20. ->
                process#terminate;
                Lwt.return_error (Control.failure "host_unreachable" [ ("host", `String host.key); ("report", `String "ssh did not connect in 20 s") ])
            | `Down ->
                let* () = Lwt_unix.sleep 0.2 in
                wait (waited +. 0.2))
      in
      wait 0.

and remote_home host = Option.fold ~none:".teaide" ~some:Remote_home.to_string host.remote.home

and run_remote host command =
  Lwt_process.with_process_full (program (Ssh.run host.ssh command)) (fun process ->
      let* () = quietly (fun () -> Lwt_io.close process#stdin) in
      let* out, err = Lwt.both (Lwt_io.read process#stdout) (Lwt_io.read process#stderr) in
      let* status = process#status in
      Lwt.return ((match status with Unix.WEXITED code -> code | WSIGNALED signal | WSTOPPED signal -> 128 + signal), out, err))

and probe host =
  let* code, out, err = run_remote host (Bundle.probe_script ~home:(remote_home host)) in
  match (code, Re.exec_opt (Re.compile (Re.str "\n---\n")) out) with
  | 0, Some found ->
      let uname = String.sub out 0 (Re.Group.start found 0) and manifest = String.sub out (Re.Group.stop found 0) (String.length out - Re.Group.stop found 0) in
      Lwt.return_ok (Bundle.Platform.of_uname (List.nth (String.split_on_char '\n' uname) (List.length (String.split_on_char '\n' uname) - 1)), manifest)
  | _ -> Lwt.return_error (Ssh.json_of_error (Ssh.classify host.ssh ~status:code err))

and install t host =
  let* probed = probe host in
  match probed with
  | Error error -> Lwt.return_error error
  | Ok (platform, manifest) -> (
      let remote_build = match manifest with "" -> None | text -> Some (Bundle.build_of_manifest text) in
      let local = Bundle.Platform.local () in
      let foreign = Option.map (fun platform -> Filename.concat (Home.bundles t.home) (Bundle.Platform.to_string platform ^ ".tar")) platform in
      let upload source build =
        let ssh = String.concat " " (List.map Filename.quote (swapped (Ssh.run host.ssh ("sh -c '" ^ Bundle.install_script ~home:(remote_home host) ~build ^ "'")))) in
        let command = match source with `Stage folder -> Printf.sprintf "COPYFILE_DISABLE=1 tar -c -h -f - -C %s . | %s" (Filename.quote folder) ssh | `Tar file -> Printf.sprintf "cat %s | %s" (Filename.quote file) ssh in
        let* status, out, err = Lwt_process.with_process_full ("/bin/sh", [| "/bin/sh"; "-c"; command |]) (fun process ->
            let* () = quietly (fun () -> Lwt_io.close process#stdin) in
            let* out, err = Lwt.both (Lwt_io.read process#stdout) (Lwt_io.read process#stderr) in
            let* status = process#status in
            Lwt.return (status, out, err))
        in
        (match source with `Stage folder -> ignore (Sys.command ("rm -rf " ^ Filename.quote folder)) | `Tar _ -> ());
        match (status, Re.exec_opt (Re.compile (Re.str "installed")) out) with
        | Unix.WEXITED 0, Some _ -> (
            let* again = probe host in
            match again with
            | Ok (_, manifest) when Bundle.build_of_manifest manifest = build ->
                host.installed <- Some build;
                Lwt.return_ok ()
            | Ok _ -> Lwt.return_error (Control.failure "checksum_mismatch" [ ("build", `String build) ])
            | Error error -> Lwt.return_error error)
        | _ -> Lwt.return_error (Control.failure "install_failed" [ ("output", `String (String.trim (out ^ err))) ])
      in
      match (platform, Bundle.local ~executable:t.executable) with
      | Some platform, Ok bundle when platform = local -> (
          match remote_build with
          | Some build when build = bundle.build ->
              host.installed <- Some build;
              Lwt.return_ok ()
          | Some _ | None -> upload (`Stage (Bundle.stage bundle)) bundle.build)
      | _, Error (`Bundle error) -> Lwt.return_error (Bundle.json_of_error error)
      | _, Ok _ -> (
          match (Option.map (fun file -> (file, Sys.file_exists file)) foreign, remote_build) with
          | Some (file, true), _ ->
              let channel = Unix.open_process_args_in "tar" [| "tar"; "-x"; "-O"; "-f"; file; "./MANIFEST" |] in
              let manifest = In_channel.input_all channel in
              ignore (Unix.close_process_in channel);
              let build = Bundle.build_of_manifest manifest in
              if Some build = remote_build then (
                host.installed <- remote_build;
                Lwt.return_ok ())
              else upload (`Tar file) build
          | _, Some build ->
              host.installed <- Some build;
              Lwt.return_ok ()
          | _, None ->
              Lwt.return_error
                (Control.failure "binary_mismatch"
                   [
                     ("local", `String (Bundle.Platform.to_string local));
                     ("remote", Option.fold ~none:`Null ~some:(fun platform -> `String (Bundle.Platform.to_string platform)) platform);
                     ( "fix",
                       `String
                         (Printf.sprintf "build TeaIDE on a %s machine, run `teaide bundle FILE` there, and put the file at %s"
                            (Option.fold ~none:"matching" ~some:Bundle.Platform.to_string platform)
                            (Option.value ~default:(Home.bundles t.home) foreign)) );
                   ])))

and channel t host upgrade =
  let home = remote_home host in
  let command =
    Printf.sprintf "exec $SHELL -l -c '%s'"
      (String.concat " "
         ([ "env" ] @ List.map (fun variable -> Remote_variable.name variable ^ "=" ^ Remote_variable.value variable) host.remote.env @ [ "TEAIDE_HOME=" ^ home; home ^ "/current/bin/teaide"; "daemon"; "attach" ]))
  in
  let process = Lwt_process.open_process (program (Ssh.run host.ssh command)) in
  let rec hello () =
    Lwt.bind (Lwt_io.read_line_opt process#stdout) (function
      | None -> Lwt.return_none
      | Some line -> (
          match Yojson.Safe.from_string line with
          | `Assoc [ ("hello", details) ] -> Lwt.return_some details
          | _ | (exception Yojson.Json_error _) -> hello ()))
  in
  let* greeted = Lwt.pick [ hello (); Lwt.map (fun () -> None) (Lwt_unix.sleep 30.) ] in
  let open Yojson.Safe.Util in
  match greeted with
  | None ->
      process#terminate;
      Lwt.return_error (Control.failure "daemon_unreachable" [ ("host", `String host.key); ("report", `String "the remote daemon did not answer") ])
  | Some details when to_int_option (member "protocol" details) <> Some Control.version ->
      process#terminate;
      Lwt.return_error
        (Control.failure "binary_mismatch" [ ("local_protocol", `Int Control.version); ("remote_protocol", member "protocol" details); ("host", `String host.key) ])
  | Some details when (match (upgrade, to_string_option (member "build" details), host.installed) with `Upgrade, Some running, Some installed -> running <> installed | _ -> false) ->
      let* () =
        quietly (fun () ->
            Lwt.bind
              (Lwt_io.write_line process#stdin (Yojson.Safe.to_string (Control.envelope_to_json { id = "upgrade"; host = None; request = Stop Keep_cores })))
              (fun () -> Lwt_io.flush process#stdin))
      in
      let* _ = Lwt.pick [ Lwt.map ignore process#status; Lwt_unix.sleep 5. ] in
      process#terminate;
      let* () = Lwt_unix.sleep 0.5 in
      channel t host `Settled
  | Some _ ->
      let* () = Lwt_io.write_line process#stdin (Yojson.Safe.to_string (`Assoc [ ("session", `String host.session) ])) in
      let* () = Lwt_io.flush process#stdin in
      host.channel <- Some process;
      let rec listen () =
        Lwt.bind (Lwt_io.read_line_opt process#stdout) (function
          | None -> Lwt.return_unit
          | Some line ->
              (match Result.bind (try Ok (Yojson.Safe.from_string line) with Yojson.Json_error report -> Error (`Control (Control.Malformed report))) Control.answer_of_json with
              | Ok { answered; outcome } -> Option.iter (fun id -> step t host (Link.Answered { id; response = outcome })) (int_of_string_opt answered)
              | Error (`Control _) -> ());
              listen ())
      in
      Lwt.async (fun () ->
          let* () = quietly listen in
          process#terminate;
          (match host.channel with
          | Some current when current == process ->
              host.channel <- None;
              host.forwards <- [];
              step t host Link.Dropped
          | Some _ | None -> ());
          Lwt.return_unit);
      Lwt.return_ok ()

let ask t host request =
  let link =
    match host.link with
    | Some link when (match Link.state link with Closed _ -> `Closed | Down _ | Dialing _ | Up -> `Open) = `Open -> link
    | Some _ | None ->
        let link, actions = Link.create () in
        host.link <- Some link;
        perform t host actions;
        Option.value ~default:link host.link
  in
  let link, id, actions = Link.ask link request in
  host.link <- Some link;
  let answer, resolver = Lwt.wait () in
  Hashtbl.replace host.waiters id resolver;
  perform t host actions;
  answer

let proxied t host project =
  let forward port =
    Lwt_mutex.with_lock host.forwarding @@ fun () ->
    match List.assoc_opt port host.forwards with
    | Some path -> Lwt.return_ok path
    | None -> (
        let path = Filename.concat t.home.run (Printf.sprintf "f%s-%d.sock" (String.sub Digestif.SHA256.(to_hex (digest_string host.key)) 0 8) port) in
        (try Sys.remove path with Sys_error _ -> ());
        let* status = Lwt_process.exec ~stdout:`Dev_null ~stderr:`Dev_null (program (Ssh.forward host.ssh ~local:path ~port)) in
        match status with
        | Unix.WEXITED 0 ->
            host.forwards <- (port, path) :: host.forwards;
            Lwt.return_ok path
        | _ -> Lwt.return_error "ssh did not forward the port") in
  let upstream id () =
    match (Hashtbl.find_opt host.proxies id, Option.map Link.state host.link) with
    | Some proxied, Some Up ->
        let rec connect again =
          let* path = forward proxied.port in
          match path with
          | Error problem -> Lwt.return_error problem
          | Ok path -> (
              let fd = Lwt_unix.socket Unix.PF_UNIX Unix.SOCK_STREAM 0 in
              Lwt.catch
                (fun () -> Lwt.map (fun () -> Ok fd) (Lwt_unix.connect fd (Unix.ADDR_UNIX path)))
                (fun exn ->
                  let* () = quietly (fun () -> Lwt_unix.close fd) in
                  host.forwards <- List.remove_assoc proxied.port host.forwards;
                  match again with `Again -> connect `Once | `Once -> Lwt.return_error (report exn)))
        in
        connect `Again
    | _ -> Lwt.return_error "the host is not connected" in
  let open Yojson.Safe.Util in
  match (member "id" project, member "port" project, member "token" project) with
  | `String id, `Int port, `String token ->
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
      Lwt.return
        (`Assoc
          (("host", `String host.key)
          :: ("url", `String (Printf.sprintf "http://127.0.0.1:%d/?token=%s" record.proxy.port token))
          :: List.filter (fun (key, _) -> key <> "url" && key <> "host") (to_assoc project)))
  | _ -> Lwt.return (`Assoc (("host", `String host.key) :: List.filter (fun (key, _) -> key <> "url" && key <> "host") (to_assoc project)))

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

let made t (remote : Cli.remote) =
  let key = Target.key remote.target in
  let control = Filename.concat t.home.run (Printf.sprintf "h%s.ctl" (String.sub Digestif.SHA256.(to_hex (digest_string key)) 0 8)) in
  {
    remote;
    key;
    ssh = Ssh.make remote ~control;
    session = Digestif.SHA256.(to_hex (digest_string (key ^ string_of_float (Unix.gettimeofday ()) ^ string_of_int (Unix.getpid ()))));
    link = None;
    waiters = Hashtbl.create 8;
    channel = None;
    master = None;
    forwards = [];
    forwarding = Lwt_mutex.create ();
    proxies = Hashtbl.create 4;
    installed = None;
  }

let release host =
  Option.iter (fun (channel : Lwt_process.process) -> channel#terminate) host.channel;
  host.channel <- None;
  Lwt.async (fun () -> quietly (fun () -> Lwt.map ignore (Lwt_process.exec ~stdout:`Dev_null ~stderr:`Dev_null (program (Ssh.exit host.ssh)))));
  Option.iter (fun (master : Lwt_process.process_full) -> master#terminate) host.master;
  host.master <- None;
  host.forwards <- []

let rec handle t (request : Control.request) =
  match request with
  | Status ->
      Lwt.return_ok
        (`Assoc
          [
            ("protocol", `Int Control.version);
            ("version", `String Release.version);
            ("build", Option.fold ~none:`Null ~some:(fun build -> `String build) t.build);
            ("pid", `Int (Unix.getpid ()));
            ("home", `String t.home.root);
            ("platform", `String (Bundle.Platform.to_string (Bundle.Platform.local ())));
            ("projects", `Int (List.length (Registry.entries t.registry)));
            ("hosts", `Int (Hashtbl.length t.hosts));
          ])
  | Projects ->
      Lwt.return_ok
        (`Assoc [ ("projects", `List (List.map (fun (entry : Registry.entry) -> describe t (project_of t entry.id)) (Registry.entries t.registry))) ])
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
              Lwt.async (fun () -> halt project))
            gone;
          let entry, how =
            match opened with
            | Added entry -> (entry, "added")
            | Known entry -> (entry, "known")
            | Moved { entry; _ } -> (entry, "moved")
            | Replaced { entry; _ } -> (entry, "replaced")
          in
          let project = project_of t entry.id in
          (match project.core with
          | Failed _ ->
              project.restarts <- [];
              project.core <- Ended
          | Starting _ | Running _ | Ended -> ());
          save t;
          let* ready = running t project in
          match ready with
          | Error error -> Lwt.return_error error
          | Ok _ -> Lwt.return_ok (`Assoc [ ("project", describe t project); ("opened", `String how) ])))
  | Close { project } -> (
      match locate t project with
      | None -> Lwt.return_ok (`Assoc [ ("project", `String project); ("was", `String "not_open") ])
      | Some found ->
          let* () = halt found in
          let registry, _ = Registry.close t.registry found.id in
          t.registry <- registry;
          Hashtbl.remove t.projects found.id;
          save t;
          Lwt.return_ok (`Assoc [ ("project", `String found.id); ("was", `String "open") ]))
  | Call { project; integration; tool; arguments } ->
      Option.fold
        ~none:(Lwt.return_error (Control.failure "unknown_project" [ ("project", `String project) ]))
        ~some:(fun found -> on_core t found (fun wire -> Wire.call wire ~integration ~tool arguments))
        (locate t project)
  | Command { project; command } ->
      Option.fold
        ~none:(Lwt.return_error (Control.failure "unknown_project" [ ("project", `String project) ]))
        ~some:(fun found -> on_core t found (fun wire -> Lwt_result.map (fun () -> `Assoc [ ("sent", `Bool true) ]) (Wire.command wire command)))
        (locate t project)
  | Hosts -> Lwt.return_ok (`Assoc [ ("hosts", `List (Hashtbl.fold (fun _ host known -> described host :: known) t.hosts [])) ])
  | Connect remote -> (
      let key = Target.key remote.target in
      let host =
        match Hashtbl.find_opt t.hosts key with
        | Some known when (match Option.map Link.state known.link with Some (Up | Down _ | Dialing _) -> `Live | Some (Closed _) | None -> `Idle) = `Live -> known
        | Some known ->
            release known;
            let fresh = { (made t remote) with proxies = known.proxies; forwarding = known.forwarding } in
            Hashtbl.replace t.hosts key fresh;
            fresh
        | None ->
            let fresh = made t remote in
            Hashtbl.replace t.hosts key fresh;
            fresh
      in
      save t;
      let* answered = Lwt.pick [ ask t host Status; Lwt.map (fun () -> Error (Control.failure "host_unreachable" [ ("host", `String key); ("report", `String "no connection in 120 s") ])) (Lwt_unix.sleep 120.) ] in
      match answered with
      | Ok remote_status -> Lwt.return_ok (`Assoc [ ("host", described host); ("remote", remote_status) ])
      | Error error -> Lwt.return_error error)
  | Disconnect { host = text } -> (
      match host_of t text with
      | None -> Lwt.return_error (Control.failure "unknown_host" [ ("host", `String text) ])
      | Some host ->
          step t host (Link.Abandoned (Error (Control.failure "disconnected" [ ("host", `String host.key) ])));
          host.link <- None;
          release host;
          let* () = Lwt.join (Hashtbl.fold (fun _ proxied stops -> proxied.proxy.stop () :: stops) host.proxies []) in
          Hashtbl.reset host.proxies;
          Lwt.return_ok (described host))
  | Files { folder; asked } -> Lwt.map (fun response -> Ok (Files.response_to_json response)) (Files.answered ~folder asked)
  | Stop cores ->
      Lwt.async (fun () ->
          let* () = Lwt_unix.sleep 0.05 in
          shutdown t cores);
      Lwt.return_ok (`Assoc [ ("stopping", `String (match cores with End_cores -> "with its cores" | Keep_cores -> "leaving its cores running")) ])

and shutdown t cores =
  let* () =
    match cores with
    | Cli.End_cores -> Lwt.join (Hashtbl.fold (fun _ project halts -> halt project :: halts) t.projects [])
    | Keep_cores -> Lwt.return_unit
  in
  Hashtbl.iter (fun _ host -> release host) t.hosts;
  save t;
  (try Sys.remove (Home.socket t.home) with Sys_error _ -> ());
  Lwt.wakeup_later t.stopped ();
  Lwt.return_unit

let run home ~executable =
  let socket = Home.socket home in
  let lock = Unix.openfile (Filename.concat home.run "daemon.lock") [ Unix.O_RDWR; O_CREAT ] 0o600 in
  match Unix.lockf lock Unix.F_TLOCK 0 with
  | exception Unix.Unix_error ((EAGAIN | EACCES), _, _) ->
      prerr_endline ("teaide: a daemon already runs on " ^ socket);
      Lwt.return_unit
  | () ->
      (try Sys.remove socket with Sys_error _ -> ());
      let read path = match Yojson.Safe.from_file path with json -> Some json | exception (Sys_error _ | Yojson.Json_error _) -> None in
      let registry = Option.fold ~none:Registry.empty ~some:(fun json -> Result.value ~default:Registry.empty (Result.map_error ignore (Registry.of_json json))) (read (Home.registry home)) in
      let ended, stopped = Lwt.wait () in
      let t =
        {
          home;
          executable;
          www = Option.value ~default:"" (Bundle.folder ~executable Shell);
          build = Result.to_option (Result.map (fun (bundle : Bundle.t) -> bundle.build) (Bundle.local ~executable));
          registry;
          projects = Hashtbl.create 8;
          hosts = Hashtbl.create 4;
          seen = Hashtbl.create 64;
          order = Queue.create ();
          stopped;
          ended;
        }
      in
      let adopt project ~pid ~port ~token =
        match living pid with
        | `Gone -> Lwt.return (launch t project)
        | `Alive -> (
            let* connected = Wire.connect ~heard:ignore ~port ~token in
            match connected with
            | Error (`Wire _) -> Lwt.return (launch t project)
            | Ok wire ->
                let parent = Adopted pid in
                project.core <- Running { parent; port; token };
                project.wire <- Some wire;
                let rec watch () =
                  let* () = Lwt_unix.sleep 2. in
                  match living pid with `Alive -> watch () | `Gone -> exited t project parent
                in
                Lwt.async watch;
                Lwt.return_unit) in
      let dispatch ?host request =
        match host with
        | None | Some "local" -> handle t request
        | Some text -> (
            match host_of t text with
            | None -> Lwt.return_error (Control.failure "unknown_host" [ ("host", `String text) ])
            | Some host when (match request with Files _ -> Option.map Link.state host.link <> Some Link.Up | _ -> false) ->
                Lwt.return_error (Control.failure "host_offline" [ ("host", described host) ])
            | Some host -> (
                let* answer = ask t host request in
                let open Yojson.Safe.Util in
                match (request, answer) with
                | Open _, Ok json ->
                    let* project = proxied t host (member "project" json) in
                    Lwt.return_ok (`Assoc (("project", project) :: List.remove_assoc "project" (to_assoc json)))
                | Projects, Ok json ->
                    let* projects =
                      Lwt_list.map_s
                        (fun project ->
                          match member "id" project with
                          | `String id when Hashtbl.mem host.proxies id -> proxied t host project
                          | _ -> Lwt.return (`Assoc (("host", `String host.key) :: List.filter (fun (key, _) -> key <> "url") (to_assoc project))))
                        (to_list (member "projects" json))
                    in
                    Lwt.return_ok (`Assoc [ ("projects", `List projects) ])
                | _ -> Lwt.return answer)) in
      let serve fd =
        let input = Lwt_io.of_fd ~mode:Lwt_io.input fd and output = Lwt_io.of_fd ~mode:Lwt_io.output fd in
        let session = ref None in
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
          send
            (`Assoc
              [
                ( "hello",
                  `Assoc [ ("protocol", `Int Control.version); ("build", Option.fold ~none:`Null ~some:(fun build -> `String build) t.build); ("pid", `Int (Unix.getpid ())) ]
                );
              ])
        in
        let rec listen () =
          Lwt.bind (Lwt_io.read_line_opt input) (function
            | None -> Lwt.return_unit
            | Some line ->
                (match Yojson.Safe.from_string line with
                | exception Yojson.Json_error report -> Lwt.async (fun () -> send (Control.failure "bad_request" [ ("report", `String report) ]))
                | `Assoc [ ("session", `String given) ] -> session := Some given
                | json -> (
                    match Control.envelope_of_json json with
                    | Error (`Control (Control.Malformed report)) ->
                        Lwt.async (fun () ->
                            send
                              (Control.answer_to_json
                                 { answered = Option.value ~default:"" Yojson.Safe.Util.(to_string_option (member "id" json)); outcome = Error (Control.failure "bad_request" [ ("report", `String report) ]) }))
                    | Ok envelope ->
                        Lwt.async (fun () ->
                            let* outcome =
                              deduped envelope (fun () ->
                                  Lwt.catch
                                    (fun () -> dispatch ?host:envelope.host envelope.request)
                                    (fun exn -> Lwt.return_error (Control.failure "daemon_failed" [ ("report", `String (report exn)) ])))
                            in
                            send (Control.answer_to_json { answered = envelope.id; outcome }))));
                listen ())
        in
        Lwt.finalize (fun () -> quietly listen) (fun () -> quietly (fun () -> Lwt_unix.close fd)) in
      List.iter
        (fun json ->
          match Control.envelope_of_json json with
          | Ok { request = Connect remote; _ } -> Hashtbl.replace t.hosts (Target.key remote.target) (made t remote)
          | Ok _ | Error (`Control _) -> ())
        (match read (Home.hosts home) with Some (`List hosts) -> hosts | _ -> []);
      let listener = Lwt_unix.socket Unix.PF_UNIX Unix.SOCK_STREAM 0 in
      let* () = Lwt_unix.bind listener (Unix.ADDR_UNIX socket) in
      Unix.chmod socket 0o600;
      Lwt_unix.listen listener 64;
      let cores = match read (Home.cores home) with Some (`Assoc cores) -> cores | _ -> [] in
      let* () =
        Lwt_list.iter_p
          (fun (entry : Registry.entry) ->
            let project = project_of t entry.id in
            let open Yojson.Safe.Util in
            match Option.map (fun core -> (member "pid" core, member "port" core, member "token" core)) (List.assoc_opt entry.id cores) with
            | Some (`Int pid, `Int port, `String token) -> adopt project ~pid ~port ~token
            | Some _ | None -> Lwt.return (launch t project))
          (Registry.entries registry)
      in
      save t;
      List.iter
        (fun signal -> ignore (Lwt_unix.on_signal signal (fun _ -> Lwt.async (fun () -> shutdown t End_cores))))
        [ Sys.sigterm; Sys.sigint ];
      Option.iter (fun owner -> Lwt.async (fun () -> Lwt.bind (Lifetime.ended owner) (fun () -> shutdown t End_cores))) (Lifetime.given ());
      let rec accept () = Lwt.bind (Lwt_unix.accept listener) (fun (fd, _) -> Lwt.async (fun () -> serve fd); accept ()) in
      Lwt.async (fun () -> quietly accept);
      t.ended

let start home ~executable =
  let socket = Home.socket home in
  let* existing = Client.request ~socket Status in
  match existing with
  | Ok status -> Lwt.return_ok status
  | Error _ ->
      let* () =
        match Unix.fork () with
      | 0 -> (
          ignore (Unix.setsid ());
          match Unix.fork () with
          | 0 ->
              let log = Unix.openfile (Filename.concat (Home.logs home) "daemon.log") [ Unix.O_WRONLY; O_CREAT; O_APPEND ] 0o600 in
              let null = Unix.openfile "/dev/null" [ Unix.O_RDONLY ] 0 in
              Unix.dup2 null Unix.stdin;
              Unix.dup2 log Unix.stdout;
              Unix.dup2 log Unix.stderr;
              Unix.execv executable [| executable; "daemon"; "run" |]
          | _ -> Unix._exit 0)
        | child -> Lwt.map ignore (Lwt_unix.waitpid [] child)
      in
      let rec poll waited =
        let* answered = Client.request ~socket Status in
        match answered with
        | Ok status -> Lwt.return_ok status
        | Error _ when waited < 20. ->
            let* () = Lwt_unix.sleep 0.1 in
            poll (waited +. 0.1)
        | Error error -> Lwt.return_error error
      in
      poll 0.

let attach home ~executable =
  let* started = start home ~executable in
  match started with
  | Error error ->
      print_endline (Yojson.Safe.to_string (`Assoc [ ("error", error) ]));
      Lwt.return_unit
  | Ok _ ->
      let fd = Lwt_unix.socket Unix.PF_UNIX Unix.SOCK_STREAM 0 in
      let* () = Lwt_unix.connect fd (Unix.ADDR_UNIX (Home.socket home)) in
      let input = Lwt_io.of_fd ~mode:Lwt_io.input fd and output = Lwt_io.of_fd ~mode:Lwt_io.output fd in
      let rec pump from into =
        Lwt.bind (Lwt_io.read_line_opt from) (function
          | None -> Lwt.return_unit
          | Some line -> Lwt.bind (Lwt_io.write_line into line) (fun () -> Lwt.bind (Lwt_io.flush into) (fun () -> pump from into)))
      in
      Lwt.pick [ quietly (fun () -> pump Lwt_io.stdin output); quietly (fun () -> pump input Lwt_io.stdout) ]
