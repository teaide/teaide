type t = { target : Target.t; config : string option; jump : Target.t list; trust : Cli.trust; control : string }

type error =
  | Host_key_unknown of { host : string }
  | Host_key_changed of { host : string }
  | Auth_failed of { host : string; report : string }
  | Unreachable of { host : string; report : string }
  | Failed of { status : int; report : string }

let make (remote : Cli.remote) ~control = { target = remote.target; config = remote.config; jump = remote.jump; trust = remote.trust; control }

let common t =
  [ "-o"; "BatchMode=yes"; "-o"; "ConnectTimeout=10" ]
  @ (match t.trust with Accept_new -> [ "-o"; "StrictHostKeyChecking=accept-new" ] | Known_hosts -> [])
  @ Option.fold ~none:[] ~some:(fun config -> [ "-F"; config ]) t.config
  @ (match t.jump with [] -> [] | hops -> [ "-J"; String.concat "," (List.map Target.key hops) ])
  @ Target.ssh t.target

let master t =
  [ "ssh"; "-M"; "-N"; "-S"; t.control; "-o"; "ControlPersist=no"; "-o"; "ServerAliveInterval=5"; "-o"; "ServerAliveCountMax=3"; "-o"; "StreamLocalBindUnlink=yes" ]
  @ common t
  @ [ "--"; Target.host_text t.target ]

let check t = [ "ssh"; "-S"; t.control; "-O"; "check" ] @ common t @ [ "--"; Target.host_text t.target ]
let exit t = [ "ssh"; "-S"; t.control; "-O"; "exit" ] @ common t @ [ "--"; Target.host_text t.target ]

let forward t ~local ~port =
  [ "ssh"; "-S"; t.control; "-O"; "forward"; "-L"; Printf.sprintf "%s:127.0.0.1:%d" local port ] @ common t @ [ "--"; Target.host_text t.target ]

let run t command = [ "ssh"; "-S"; t.control ] @ common t @ [ "--"; Target.host_text t.target; command ]

type ended = Connection | Command

let ended (status : Exit_status.t) =
  let own = Exit_status.Exited 255 in
  match status with Signalled _ -> Connection | Exited _ -> ( match status = own with true -> Connection | false -> Command)

let quote text =
  "'" ^ String.concat "'\\''" (String.split_on_char '\'' text) ^ "'"

let classify t ~status report =
  let host = Target.host_text t.target and trimmed = String.trim report in
  Option.value ~default:(Failed { status; report = trimmed })
    (List.find_map
       (fun (pattern, error) -> Option.map (fun _ -> error) (Re.exec_opt (Re.compile (Re.Perl.re ~opts:[ `Caseless ] pattern)) report))
       [
         ("REMOTE HOST IDENTIFICATION HAS CHANGED", Host_key_changed { host });
         ("Host key verification failed|No [A-Z0-9-]+ host key is known", Host_key_unknown { host });
         ("Permission denied", Auth_failed { host; report = trimmed });
         ( "Could not resolve hostname|Connection refused|timed out|No route to host|Network is unreachable|Connection closed by|kex_exchange_identification",
           Unreachable { host; report = trimmed } );
       ])

let json_of_error error =
  Fault.json
    (match error with
    | Host_key_unknown { host } ->
        { (Fault.coded Host_key_unknown) with host = Some host; fix = Some ("connect once with ssh " ^ host ^ " to check and accept its key, or pass --accept-new") }
    | Host_key_changed { host } -> { (Fault.coded Host_key_changed) with host = Some host }
    | Auth_failed { host; report } ->
        { (Fault.coded Auth_failed) with host = Some host; report = Some report; fix = Some "load a key into ssh-agent; TeaIDE never asks for passwords" }
    | Unreachable { host; report } -> { (Fault.coded Host_unreachable) with host = Some host; report = Some report }
    | Failed { status; report } -> { (Fault.coded Ssh_failed) with status = Some (Foreign (`Int status)); report = Some report })
