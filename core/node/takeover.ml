open Lwt.Syntax

type t = { pid : int }
type role = Core | Daemon

type build = Same | Other | Unknown

let compared ~ours ~theirs =
  match (ours, theirs) with
  | Some ours, Some theirs when String.equal ours theirs -> Same
  | Some _, (Some _ | None) -> Other
  | None, (Some _ | None) -> Unknown

let described ~uid ~pid role line =
  match (role, List.filter (fun word -> word <> "") (String.split_on_char ' ' (String.trim line))) with
  | Core, owner :: executable :: "core" :: _ | Daemon, owner :: executable :: "daemon" :: "run" :: _ when int_of_string_opt owner = Some uid -> (
      match Filename.basename executable with "teaide" | "main.exe" -> Some { pid } | _ -> None)
  | (Core | Daemon), _ -> None

let of_process ~pid role =
  Option.bind
    (match Unix.open_process_args_in "/bin/ps" [| "ps"; "-o"; "uid="; "-o"; "args="; "-p"; string_of_int pid |] with
    | exception Unix.Unix_error _ -> None
    | channel ->
        let line = In_channel.input_line channel in
        ignore (Unix.close_process_in channel);
        line)
    (described ~uid:(Unix.getuid ()) ~pid role)

let pause = Duration.of_seconds 0.2
let patience = Duration.of_seconds 5.
let signalled t signal = try Unix.kill t.pid signal with Unix.Unix_error _ -> ()

let stopped ~project t =
  let rec gone waited =
    match Lock.current ~project with
    | Live holder when holder.pid = t.pid && Duration.compare waited patience >= 0 ->
        signalled t Sys.sigkill;
        Duration.sleep pause
    | Live holder when holder.pid = t.pid ->
        let* () = Duration.sleep pause in
        gone (Duration.add waited pause)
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
    | () ->
        let* () = Duration.sleep pause in
        gone (Duration.add waited pause)
  in
  gone Duration.zero

let terminated t =
  signalled t Sys.sigterm;
  ended t
