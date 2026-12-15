let failures = ref 0

let check name ok =
  if ok then Printf.printf "ok    %s\n" name
  else (
    incr failures;
    Printf.printf "FAIL  %s\n" name)

let run dir args =
  let command = String.concat " " (List.map Filename.quote ("git" :: "-C" :: dir :: args)) in
  let channel = Unix.open_process_in (command ^ " 2>/dev/null") in
  let output = In_channel.input_all channel in
  ignore (Unix.close_process_in channel);
  String.trim output

let () =
  let scratch = Filename.temp_dir "teaide-pull-checkout" "" in
  let origin = Filename.concat scratch "origin.git" and work = Filename.concat scratch "work" and marker = Filename.concat scratch "injected" in
  let identity = [ "-c"; "user.name=Fixture"; "-c"; "user.email=fixture@example.invalid" ] in
  ignore (run scratch [ "init"; "-q"; "--bare"; origin ]);
  ignore (run scratch [ "init"; "-q"; "-b"; "main"; work ]);
  Out_channel.with_open_bin (Filename.concat work "a.txt") (fun channel -> output_string channel "main\n");
  ignore (run work [ "add"; "a.txt" ]);
  ignore (run work (identity @ [ "commit"; "-q"; "-m"; "main" ]));
  let main = run work [ "rev-parse"; "main" ] in
  ignore (run work [ "remote"; "add"; "origin"; origin ]);
  ignore (run work [ "push"; "-q"; "origin"; "main" ]);
  Out_channel.with_open_bin (Filename.concat work "a.txt") (fun channel -> output_string channel "the pull request\n");
  ignore (run work (identity @ [ "commit"; "-q"; "-am"; "the pull request" ]));
  ignore (run work [ "push"; "-q"; "origin"; "HEAD:refs/pull/7/head" ]);
  ignore (run work [ "reset"; "-q"; "--hard"; main ]);
  let checkout arguments = List.find_map (fun (tool : Tool.t) -> if tool.name = "git_checkout_pull_request" then Some (tool.run arguments) else None) (Git.tools work) in
  let injected = checkout (`Assoc [ ("number", `Int 7); ("branch", `String "feature"); ("remote", `String ("--upload-pack=touch " ^ marker ^ ";")) ]) in
  check "a remote that is not one of the repository's is refused" (match injected with Some (Error _) -> true | Some (Ok _) | None -> false);
  check "and its --upload-pack never runs" (not (Sys.file_exists marker));
  let named_main = checkout (`Assoc [ ("number", `Int 7); ("branch", `String "main") ]) in
  check "a pull request whose head is named main checks out as pr/7/main" (match named_main with Some (Ok json) -> Yojson.Basic.Util.(member "branch" json) = `String "pr/7/main" | Some (Error _) | None -> false);
  check "and the local main is untouched" (run work [ "rev-parse"; "main" ] = main);
  ignore (Sys.command ("rm -rf " ^ Filename.quote scratch));
  exit (if !failures = 0 then 0 else 1)
