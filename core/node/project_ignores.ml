let write_if_missing ~project =
  let file = Filename.concat project ".gitignore" in
  if Sys.file_exists file then Ok ()
  else
    match
      Out_channel.with_open_bin file (fun channel ->
          Out_channel.output_string channel
            (String.concat "\n"
               [
                 "# Written by TeaIDE when it made this folder a git repository: dependencies, build output and secrets stay out of git.";
                 ".env";
                 ".env.*";
                 "!.env.example";
                 "node_modules/";
                 "_build/";
                 "dist/";
                 "build/";
                 "target/";
                 "__pycache__/";
                 ".venv/";
                 ".DS_Store";
                 "";
               ]))
    with
    | () -> Ok ()
    | exception Sys_error report -> Error (`Project_ignores report)
