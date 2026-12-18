let run folder arguments =
  Lwt.catch
    (fun () ->
      let environment = Array.append [| "GIT_TERMINAL_PROMPT=0" |] (Unix.environment ()) in
      Lwt_process.with_process_full ~env:environment ("git", Array.of_list ("git" :: "-C" :: folder :: arguments)) (fun process ->
          Lwt.bind (Lwt_io.close process#stdin) (fun () ->
              Lwt.bind (Lwt.both (Lwt_io.read process#stdout) (Lwt_io.read process#stderr)) (fun (out, err) ->
                  Lwt.map
                    (function
                      | Unix.WEXITED 0 -> Ok out
                      | Unix.WEXITED _ | Unix.WSIGNALED _ | Unix.WSTOPPED _ ->
                          Error (`Git (String.concat " " ("git" :: arguments) ^ ": " ^ String.trim err)))
                    process#status))))
    (fun failure -> Lwt.return_error (`Git (Printexc.to_string failure)))

let answer folder arguments =
  match Child_output.read ~input:Inherit ~errors:Quiet "git" ("-C" :: folder :: arguments) In_channel.input_all with
  | Unix.WEXITED 0, output -> Some output
  | (WEXITED _ | WSIGNALED _ | WSTOPPED _), _ | exception Unix.Unix_error _ -> None
