open QCheck2

let posix =
  [ (Sys.sighup, 1); (Sys.sigint, 2); (Sys.sigquit, 3); (Sys.sigabrt, 6); (Sys.sigkill, 9); (Sys.sigsegv, 11); (Sys.sigpipe, 13); (Sys.sigalrm, 14); (Sys.sigterm, 15) ]

let () =
  Pbt.run
    [
      Test.make ~name:"an exit code is the code the process gave" ~count:(Pbt.count 200) ~print:string_of_int Gen.(int_range 0 255) (fun code ->
          Exit_status.code (Exit_status.of_unix (Unix.WEXITED code)) = code);
      Test.make ~name:"a killed or stopped process is 128 plus the signal's POSIX number, never OCaml's own below zero" ~count:(Pbt.count 200)
        ~print:(fun (signal, _) -> string_of_int signal)
        Gen.(pair (oneof_list (List.map fst posix @ [ Sys.sigusr1; Sys.sigchld; -999 ])) bool)
        (fun (signal, stopped) ->
          let status = match stopped with true -> Unix.WSTOPPED signal | false -> Unix.WSIGNALED signal in
          Exit_status.code (Exit_status.of_unix status) = 128 + Option.value ~default:0 (List.assoc_opt signal posix));
      Test.make ~name:"a shell's $? reads as no such program only for its own not-found code, else as the code the program ended with" ~count:(Pbt.count 200)
        ~print:string_of_int Gen.(int_range 0 255) (fun shelled ->
          match Exit_status.of_shell shelled with
          | Unfound -> List.length (List.filter (fun other -> Exit_status.of_shell other = Unfound) (List.init 256 Fun.id)) = 1
          | Ended ended -> ended = shelled);
    ]
