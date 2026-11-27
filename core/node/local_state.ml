let keep_out_of_git ~project =
  let folder = Filename.concat project ".teaide" in
  let file = Filename.concat folder ".gitignore" in
  if Sys.file_exists file then Ok ()
  else
    match
      if not (Sys.file_exists folder) then Unix.mkdir folder 0o755;
      Out_channel.with_open_bin file (fun channel ->
          Out_channel.output_string channel
            (String.concat "\n"
               [
                 "# Written by TeaIDE: its state on this machine stays out of git; what is meant to be shared does not.";
                 "*";
                 "!/threads/";
                 "!/threads/**";
                 "!/workspace/";
                 "!/workspace/**";
                 "!/rules/";
                 "!/rules/**";
                 "!/agents.json";
                 "";
               ]))
    with
    | () -> Ok ()
    | exception Sys_error report -> Error (`Local_state report)
    | exception Unix.Unix_error (code, _, _) -> Error (`Local_state (Unix.error_message code))
