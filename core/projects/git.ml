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
  let read, write = Unix.pipe ~cloexec:true () in
  let quiet = Unix.openfile "/dev/null" [ Unix.O_WRONLY ] 0 in
  let printed =
    match Unix.create_process "git" (Array.of_list ("git" :: "-C" :: folder :: arguments)) Unix.stdin write quiet with
    | exception Unix.Unix_error _ ->
        Unix.close write;
        None
    | child ->
        Unix.close write;
        let output = In_channel.input_all (Unix.in_channel_of_descr read) in
        let rec reaped () = match Unix.waitpid [] child with _, status -> status | exception Unix.Unix_error (Unix.EINTR, _, _) -> reaped () in
        (match reaped () with Unix.WEXITED 0 -> Some output | WEXITED _ | WSIGNALED _ | WSTOPPED _ -> None)
  in
  Unix.close quiet;
  (try Unix.close read with Unix.Unix_error _ -> ());
  printed
