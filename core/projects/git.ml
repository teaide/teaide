let run folder arguments =
  Lwt.catch
    (fun () ->
      Lwt.map
        (function
          | Error (`Git_program missing) -> Error (`Git (Git_program.explained missing))
          | Ok { Git_program.status = Unix.WEXITED 0; out; _ } -> Ok out
          | Ok { err; _ } -> Error (`Git (String.concat " " ("git" :: arguments) ^ ": " ^ String.trim err)))
        (Git_program.run ~env:[ ("GIT_TERMINAL_PROMPT", "0") ] ("-C" :: folder :: arguments)))
    (fun failure -> Lwt.return_error (`Git (Printexc.to_string failure)))

let answer folder arguments =
  match Git_program.read ~input:Inherit ~errors:Quiet ("-C" :: folder :: arguments) In_channel.input_all with
  | Ok (Unix.WEXITED 0, output) -> Some output
  | Ok ((WEXITED _ | WSIGNALED _ | WSTOPPED _), _) | Error (`Git_program Git_program.Not_installed) | exception Unix.Unix_error _ -> None
