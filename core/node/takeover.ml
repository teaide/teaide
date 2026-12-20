type t = { pid : int }
type role = Core | Daemon

let of_process ~pid role =
  let described =
    match Unix.open_process_args_in "/bin/ps" [| "ps"; "-o"; "uid="; "-o"; "args="; "-p"; string_of_int pid |] with
    | exception Unix.Unix_error _ -> None
    | channel ->
        let line = In_channel.input_line channel in
        ignore (Unix.close_process_in channel);
        line
  in
  Option.bind described (fun line ->
      match (role, List.filter (fun word -> word <> "") (String.split_on_char ' ' (String.trim line))) with
      | Core, uid :: executable :: "core" :: _ | Daemon, uid :: executable :: "daemon" :: "run" :: _ when int_of_string_opt uid = Some (Unix.getuid ()) -> (
          match Filename.basename executable with "teaide" | "main.exe" -> Some { pid } | _ -> None)
      | (Core | Daemon), _ -> None)

let of_holder (holder : Lock.holder) = of_process ~pid:holder.pid Core
let pause = Duration.of_seconds 0.2
let patience = Duration.of_seconds 5.
let signalled t signal = try Unix.kill t.pid signal with Unix.Unix_error _ -> ()

let stopped ~project t =
  let rec gone waited =
    match Lock.current ~project with
    | Live holder when holder.pid = t.pid && Duration.compare waited patience >= 0 ->
        signalled t Sys.sigkill;
        Duration.sleep pause
    | Live holder when holder.pid = t.pid -> Lwt.bind (Duration.sleep pause) (fun () -> gone (Duration.add waited pause))
    | Live _ | Stale -> Lwt.return_unit
  in
  signalled t Sys.sigterm;
  gone Duration.zero

let ended t =
  let rec gone waited =
    match Unix.kill t.pid 0 with
    | exception Unix.Unix_error _ -> Lwt.return_unit
    | () when Duration.compare waited patience >= 0 ->
        signalled t Sys.sigkill;
        Duration.sleep pause
    | () -> Lwt.bind (Duration.sleep pause) (fun () -> gone (Duration.add waited pause))
  in
  gone Duration.zero

let terminated t =
  signalled t Sys.sigterm;
  ended t
