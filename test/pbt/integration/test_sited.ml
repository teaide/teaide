(* A chat in a worktree: the project's own git and terminal servers run its calls there, a folder that is no worktree
   of the project is refused, and calls made for no chat stay in the project. *)
let () =
  Unix.putenv "TEAIDE_KEYCHAIN" "memory";
  Unix.putenv "TEAIDE_CONFIG" (Pbt.temp_dir "teaide-sited-config-")

let () =
  let mcp = Filename.concat (Sys.getcwd ()) "../../../integrations/teaide_mcp.exe" in
  let place name = Unix.realpath (Pbt.temp_dir name) in
  let project = place "teaide-sited-" and stranger = place "teaide-sited-other-" in
  let worktree = Filename.concat (place "teaide-sited-trees-") "no-ai" in
  let git folder arguments =
    match Lwt_main.run (Git_program.run ([ "-C"; folder; "-c"; "user.name=Fixture"; "-c"; "user.email=fixture@example.invalid" ] @ arguments)) with
    | Ok { status = Unix.WEXITED 0; _ } -> ()
    | Ok { err; _ } -> failwith err
    | Error (`Git_program why) -> failwith (Git_program.explained why)
  in
  List.iter (fun folder -> git folder [ "init"; "-q"; "-b"; "main" ]) [ project; stranger ];
  git project [ "commit"; "-q"; "--allow-empty"; "-m"; "Fixture" ];
  git project [ "worktree"; "add"; "-q"; "-b"; "no-ai"; worktree ];
  Sys.mkdir (Filename.concat project ".teaide") 0o755;
  let server name =
    Printf.sprintf {|{"name":%S,"title":%S,"category":"Test","use":"demo","demo":{"transport":"stdio","command":%S,"args":[%S],"env":{}},"needs":[]}|} name name mcp name
  in
  Out_channel.with_open_bin
    (List.fold_left Filename.concat project [ ".teaide"; "integrations.json" ])
    (fun channel -> Printf.fprintf channel {|{"integrations":[%s,%s]}|} (server "git") (server "terminal"));
  Result.iter_error (fun _ -> failwith "trust") (Trust.grant ~project);
  let hub = Integration.Hub.start ~project ~path:[] in
  Lwt_main.run (Integration.Hub.connected hub);
  let call integration tool arguments () = Integration.Hub.call hub ~integration ~tool (Yojson.Safe.from_string arguments) in
  let said run = match Lwt_main.run (run ()) with Ok json -> Yojson.Safe.to_string json | Error error -> "refused " ^ Yojson.Basic.to_string (Integration.Hub.error_to_json error) in
  let holds text word = Re.execp (Re.compile (Re.str word)) text in
  let checked name text word = if not (holds text word) then failwith (Printf.sprintf "%s: %s is not in %s" name word text) else print_endline ("ok  " ^ name) in
  let there run () = Integration.Hub.working_in worktree run in
  checked "git in the project" (said (call "git" "git_status" "{}")) {|"branch":"main"|};
  checked "git in the chat's worktree" (said (there (call "git" "git_status" "{}"))) {|"branch":"no-ai"|};
  checked "a command in the chat's worktree" (said (there (call "terminal" "run_command" {|{"command":"pwd"}|}))) worktree;
  checked "a folder named by the call wins" (said (there (call "terminal" "run_command" (Printf.sprintf {|{"command":"pwd","cwd":%S}|} project)))) project;
  checked "another repository is refused" (said (call "git" "git_status" (Printf.sprintf {|{"cwd":%S}|} stranger))) "is not a worktree of this repository"
