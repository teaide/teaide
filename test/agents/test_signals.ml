let () =
  Filename.set_temp_dir_name "/tmp";
  let project = Filename.temp_dir "teaide-signals" "" in
  let ended () =
    Lwt_main.run (Lwt_process.pread ("/bin/sh", [| "/bin/sh"; "-c"; "{ { yes 2>/dev/null; echo ended with $? >&2; } | head -1 >/dev/null; } 2>&1" |]))
  in
  let alone = ended () in
  let hub = Integration.Hub.start ~project ~path:[] in
  Servers.Core.served (Servers.Core.started ~widest:(Agents.widest ~project hub)) ~project;
  match ended () with
  | from_core when String.equal alone from_core -> print_endline "ok    a command the core starts meets a closed pipe as it does in a terminal"
  | from_core ->
      Printf.printf "FAIL  a command on a closed pipe: %s in a terminal, %s from the core\n" (String.trim alone) (String.trim from_core);
      exit 1
