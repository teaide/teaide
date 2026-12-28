(* The commands a project offers are its file's, whatever happens to the file, and a call reaches exactly the declared
   program with exactly its arguments. *)
open QCheck2

(** What a person or an agent does to [.teaide/commands.json]. *)
type edit = Declares of string list | Removes | Breaks

let shown = function Declares names -> "declares " ^ String.concat ", " names | Removes -> "removes" | Breaks -> "breaks"

let project () =
  let dir = Unix.realpath (Pbt.temp_dir "teaide-pbt-offered") in
  Unix.mkdir (Filename.concat dir ".teaide") 0o755;
  dir

let file project = Filename.concat project ".teaide/commands.json"
let write project text = Out_channel.with_open_bin (file project) (fun channel -> output_string channel text)

let entry ?(program = "tool") ?(arguments = []) ?(parameters = []) () =
  `Assoc [ ("program", `String program); ("arguments", `List (List.map (fun word -> `String word) arguments)); ("parameters", `Assoc parameters); ("reach", `String "reads") ]

let book commands = Yojson.Safe.to_string (`Assoc [ ("commands", `Assoc commands) ])
let words = Gen.(string_size ~gen:(oneof [ printable; char; oneof_list [ '\''; '"'; '\\'; '$'; '`'; '\n'; ' '; '*'; '~' ] ]) (int_range 0 12))
let unbroken text = String.map (function '\000' -> '0' | char -> char) text

let () =
  let edited = project () in
  let hub = Integration.Hub.start ~project:edited ~path:[] in
  let tool = Filename.concat (Pbt.temp_dir "teaide-pbt-offered-tool") "tool" in
  Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_binary ] 0o755 tool (fun channel ->
      output_string channel
        "#!/bin/sh\nfor a in \"$@\"; do printf '%s\\0' \"$a\"; done > \"$TMPDIR/.argv\"\ncat > \"$TMPDIR/.in\"\ncat \"$TMPDIR/.out\"\ncat \"$TMPDIR/.err\" >&2\nexit $(cat \"$TMPDIR/.code\")\n");
  Pbt.run
    [
      Test.make ~name:"after any edits of the file the commands offered are the ones it declares, a broken file keeping the last ones" ~count:(Pbt.count 40)
        ~print:Print.(list shown)
        Gen.(list_size (int_range 1 6) (oneof_weighted [ (4, map (fun picks -> Declares (List.sort_uniq compare picks)) (list_size (int_range 0 3) (oneof_list [ "gen.run"; "lint"; "db.dump" ]))); (2, pure Removes); (1, pure Breaks) ]))
        (fun edits ->
          let project = edited in
          if Sys.file_exists (file project) then Sys.remove (file project);
          let fresh = Project_command.hosted hub ~project Unhosted in
          let offered () = List.sort compare (List.map (fun (reach : Integration.Hub.reach) -> reach.tool.name) (List.filter_map (fun name -> Result.to_option (Integration.Hub.tool hub ~integration:"commands" ~tool:name)) [ "gen_run"; "lint"; "db_dump" ])) in
          ignore
            (List.fold_left
               (fun (at, stamp, wanted) edit ->
                 let wanted =
                   match edit with
                   | Declares names ->
                       write project (book (List.map (fun name -> (name, entry ())) names));
                       List.sort compare (List.map (String.map (function '.' -> '_' | other -> other)) names)
                   | Removes ->
                       if Sys.file_exists (file project) then Sys.remove (file project);
                       []
                   | Breaks ->
                       write project "{\"commands\": {";
                       wanted
                 in
                 if Sys.file_exists (file project) then Unix.utimes (file project) at at;
                 let stamp = Project_command.hosted hub ~project stamp in
                 if offered () <> wanted then Test.fail_reportf "after it %s: %s" (shown edit) (Print.(list string) (offered ()));
                 (at +. 1., stamp, wanted))
               (1000., fresh, []) edits);
          true);
      Test.make ~name:"a declaration written into the file leaves everything else in it as it was, and the file as readable as it was" ~count:(Pbt.count 100)
        ~print:Print.(pair Yojson.Safe.to_string (list (pair string Yojson.Safe.to_string)))
        Gen.(
          pair (map (fun json -> (Yojson.Safe.to_basic json :> Yojson.Safe.t)) Pbt.json)
            (map (List.sort_uniq (fun (a, _) (b, _) -> compare a b)) (list_size (int_range 0 3) (pair (oneof_list [ "$schema"; "version"; "notes" ]) (map (fun json -> (Yojson.Safe.to_basic json :> Yojson.Safe.t)) Pbt.json)))))
        (fun (extra, others) ->
          let project = project () in
          let kept = match entry () with `Assoc fields -> `Assoc (fields @ [ ("note", extra) ]) in
          let before = others @ [ ("commands", `Assoc [ ("lint", kept) ]) ] in
          write project (Yojson.Safe.to_string (`Assoc before));
          Unix.chmod (file project) 0o644;
          let proposal =
            Result.get_ok
              (Project_command.proposed
                 (Yojson.Safe.from_string {|{"name":"gen.run","entry":{"title":"t","about":"a","program":"p","arguments":[],"parameters":{},"reach":"reads","seconds":5}}|}))
          in
          match Project_command.written ~project proposal with
          | Error why -> Test.fail_report why
          | Ok _ -> (
              match Yojson.Safe.from_file (file project) with
              | `Assoc after ->
                  let commands = match List.assoc "commands" after with `Assoc commands -> commands | _ -> [] in
                  let same a b = Yojson.Safe.to_string a = Yojson.Safe.to_string b in
                  (List.for_all (fun (key, value) -> match List.assoc_opt key after with Some now -> same now value | None -> false) others || Test.fail_reportf "now %s" (Yojson.Safe.to_string (`Assoc after)))
                  && (same (List.assoc "lint" commands) kept || Test.fail_report "the other command changed")
                  && ((Unix.stat (file project)).st_perm = 0o644 || Test.fail_reportf "its mode is %o" (Unix.stat (file project)).st_perm)
                  && (Sys.readdir (Filename.concat project ".teaide") = [| "commands.json" |] || Test.fail_report "a draft is left")
              | _ -> Test.fail_report "it is no object"));
      Test.make ~name:"the declared program, whatever it is called, gets exactly the words declared and chosen, and its two outputs and code come back apart"
        ~count:(Pbt.count 150)
        ~print:Print.(quad string (list string) (triple string string (option string)) (triple string string int))
        Gen.(
          quad
            (oneof [ oneof_list [ "tool"; "eval"; "exit"; "exec"; "test"; "cd"; "printf"; "if"; "a b"; "it's"; "A=b"; "return"; "command" ]; string_size ~gen:(char_range 'a' 'z') (int_range 5 9) ])
            (list_size (int_range 0 4) (map unbroken words))
            (triple (map (fun text -> "w" ^ unbroken text) words) (map (fun text -> "c" ^ unbroken text) words) (option (map unbroken words)))
            (triple words words (int_range 0 120)))
        (fun (name, literals, (word, choice, input), (out, err, code)) ->
          let project = project () in
          let bin = Pbt.temp_dir "teaide-pbt-offered-bin" in
          let kept label text = Out_channel.with_open_bin (Filename.concat bin label) (fun channel -> output_string channel text) in
          kept ".out" out;
          kept ".err" err;
          kept ".code" (string_of_int code);
          Unix.symlink tool (Filename.concat bin name);
          let literals = List.map (fun text -> if String.starts_with ~prefix:"{" text then "." ^ text else text) literals in
          write project
            (book
               [
                 ( "run",
                   entry ~program:name
                     ~arguments:(literals @ [ "{word}"; "{choice}" ])
                     ~parameters:
                       ([ ("word", `Assoc [ ("word", `String "a word") ]); ("choice", `Assoc [ ("choice", `List [ `String choice ]) ]) ]
                       @ Option.fold ~none:[] ~some:(fun _ -> [ ("text", `Assoc [ ("input", `String "text") ]) ]) input)
                     () );
               ]);
          let command = match Project_command.declared ~project with Ok [ command ] -> command | Ok _ -> Test.fail_report "not one command" | Error why -> Test.fail_report why in
          match Project_command.called command (`Assoc ([ ("word", `String word); ("choice", `String choice) ] @ Option.fold ~none:[] ~some:(fun text -> [ ("text", `String text) ]) input)) with
          | Error why -> Test.fail_report why
          | Ok call ->
              let env = [| "PATH=" ^ bin ^ ":/usr/bin:/bin"; "TMPDIR=" ^ bin |] in
              let output, ended =
                let channel = Unix.open_process_args_full "/bin/sh" [| "sh"; "-c"; Project_command.script call |] env in
                let stdout, _, _ = channel in
                let output = In_channel.input_all stdout in
                (output, Exit_status.code (Exit_status.of_unix (Unix.close_process_full channel)))
              in
              let answer = Project_command.answered call ~output ~ending:(Exited ended) ~took:Duration.zero in
              let read label = match In_channel.with_open_bin (Filename.concat bin label) In_channel.input_all with text -> text | exception Sys_error _ -> "(it did not run)" in
              let argv = String.concat "" (List.map (fun text -> text ^ "\000") (literals @ [ word; choice ])) in
              (read ".argv" = argv || Test.fail_reportf "argv %S for %S, saying %S" (read ".argv") argv output)
              && (read ".in" = Option.value ~default:"" input || Test.fail_reportf "stdin %S" (read ".in"))
              && ((answer.stdout, answer.stderr, answer.exit_code) = (out, err, code) || Test.fail_reportf "answered %S, %S, %d" answer.stdout answer.stderr answer.exit_code));
      Test.make ~name:"a declaration no program could be started with is refused" ~count:(Pbt.count 30) ~print:Print.(pair int string)
        Gen.(pair (int_range 0 3) (map2 (fun a b -> unbroken a ^ "\000" ^ b) words words))
        (fun (at, word) ->
          let project = project () in
          let word = "x" ^ word in
          write project
            (book
               [
                 ( "run",
                   match at with
                   | 0 -> entry ~program:word ()
                   | 3 -> entry ~program:("-" ^ unbroken word) ()
                   | 1 -> entry ~arguments:[ word ] ()
                   | _ -> entry ~arguments:[ "{c}" ] ~parameters:[ ("c", `Assoc [ ("choice", `List [ `String word ]) ]) ] () );
               ]);
          match Project_command.declared ~project with Error _ -> true | Ok _ -> Test.fail_report "it is offered");
    ]
