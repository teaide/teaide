type t = { pid : int }

let of_holder (holder : Lock.holder) =
  let described =
    match Unix.open_process_args_in "/bin/ps" [| "ps"; "-o"; "uid="; "-o"; "args="; "-p"; string_of_int holder.pid |] with
    | exception Unix.Unix_error _ -> None
    | channel ->
        let line = In_channel.input_line channel in
        ignore (Unix.close_process_in channel);
        line
  in
  Option.bind described (fun line ->
      match List.filter (fun word -> word <> "") (String.split_on_char ' ' (String.trim line)) with
      | uid :: executable :: "core" :: _ when int_of_string_opt uid = Some (Unix.getuid ()) -> (
          match Filename.basename executable with "teaide" | "main.exe" -> Some { pid = holder.pid } | _ -> None)
      | _ -> None)

let stopped ~project t =
  let pause = Duration.of_seconds 0.2 and patience = Duration.of_seconds 5. in
  let signalled signal = try Unix.kill t.pid signal with Unix.Unix_error _ -> () in
  let rec gone waited =
    match Lock.current ~project with
    | Live holder when holder.pid = t.pid && Duration.compare waited patience >= 0 ->
        signalled Sys.sigkill;
        Duration.sleep pause
    | Live holder when holder.pid = t.pid -> Lwt.bind (Duration.sleep pause) (fun () -> gone (Duration.add waited pause))
    | Live _ | Stale -> Lwt.return_unit
  in
  signalled Sys.sigterm;
  gone Duration.zero
