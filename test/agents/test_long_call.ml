let () =
  let project = Filename.temp_dir "teaide-long" "" in
  let server =
    Integration.Client.Process { command = Unix.realpath Sys.argv.(1); args = [ "terminal" ]; env = []; withheld = []; cwd = project; path = [] }
  in
  let ran client command =
    Lwt.map
      (Result.fold ~ok:Yojson.Safe.to_string ~error:(function `Client error -> Yojson.Basic.to_string (Integration.Client.error_to_json error) | `Http _ -> "http"))
      (Integration.Client.call client "run_command" (`Assoc [ ("command", `String command) ]))
  in
  let answers =
    Lwt_main.run
      (Lwt.bind (Integration.Client.connect server) (function
        | Error _ -> Lwt.return [ ("the terminal starts", "", "no connection") ]
        | Ok (client, _) ->
            Lwt_list.map_p
              (fun (what, wanted, command) -> Lwt.map (fun answer -> (what, wanted, answer)) (ran client command))
              [
                ("a command that runs longer than 30 seconds is waited for", "built", "sleep 32; echo built");
                ("a command the terminal starts meets a closed pipe as it does in a terminal", "ended with 141", "{ { yes 2>/dev/null; echo ended with $? >&2; } | head -1 >/dev/null; } 2>&1");
              ]))
  in
  let failed =
    List.filter
      (fun (what, wanted, answer) ->
        let met = List.exists (fun at -> String.starts_with ~prefix:wanted (String.sub answer at (String.length answer - at))) (List.init (String.length answer) Fun.id) in
        print_endline (if met then "ok    " ^ what else "FAIL  " ^ what ^ ": " ^ answer);
        not met)
      answers
  in
  if failed <> [] then exit 1
