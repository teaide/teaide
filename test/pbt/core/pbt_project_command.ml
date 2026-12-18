open QCheck2

let () =
  Sys.set_signal Sys.sigpipe Sys.Signal_ignore;
  let declaration =
    {|{"commands": {"gen.generate": {"title": "gen generate", "program": "tools/gen.sh",
       "arguments": ["-gen", "{gen}", "-dialect", "{dialect}", "-name", "{name}", "-"],
       "parameters": {"gen": {"choice": ["xml", "caml"]}, "dialect": {"choice": ["sqlite", "mysql"]},
                      "name": {"word": "a module name"}, "sql": {"input": "your query"}},
       "reach": "reads", "seconds": 20},
     "gen.write": {"program": "tools/gen.sh", "arguments": ["-write"], "parameters": {"sql": {"input": "your query"}}}}}|}
  in
  let project () =
    let dir = Unix.realpath (Filename.temp_dir "teaide-pbt-command" "") in
    let written path text ~mode =
      let file = Filename.concat dir path in
      ignore (Sys.command (Filename.quote_command "mkdir" [ "-p"; Filename.dirname file ]));
      Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_trunc; Open_binary ] mode file (fun channel -> output_string channel text)
    in
    written ".teaide/commands.json" declaration ~mode:0o644;
    written "README.md" "Shop\n" ~mode:0o644;
    written "tools/gen.sh"
      "#!/bin/sh\nfor a in \"$@\"; do printf '[%s]' \"$a\"; done\nprintf '\\n'\ncat\nprintf 'warned %s\\n' \"$2\" >&2\necho made > made.txt\nexit 3\n"
      ~mode:0o755;
    dir
  in
  let tree dir =
    let rec walk relative =
      let full = Filename.concat dir relative in
      match Sys.is_directory full with
      | true -> List.concat_map (fun name -> walk (Filename.concat relative name)) (List.sort compare (Array.to_list (Sys.readdir full)))
      | false -> [ (relative, In_channel.with_open_bin full In_channel.input_all) ]
    in
    List.concat_map walk (List.sort compare (Array.to_list (Sys.readdir dir)))
  in
  let found project name = List.find (fun command -> Project_command.name command = name) (Result.get_ok (Project_command.declared ~project)) in
  let text = Gen.(string_size ~gen:(oneof [ printable; oneof_list [ '\n'; '\''; '"'; '$'; '`'; '\\'; ';'; '|' ] ]) (int_range 0 60)) in
  let session = Protocol.Session_id "s1" and widget = Protocol.Widget_id "QueryGen" in
  Pbt.run
    [
      Test.make ~name:"D112: a typed command's arguments reach the program as argv and its input as stdin, byte for byte, with stderr apart"
        ~count:(Pbt.count 8)
        ~print:Print.(quad string string string string)
        Gen.(quad (oneof_list [ "xml"; "caml" ]) (oneof_list [ "sqlite"; "mysql" ]) (oneof_list [ "Users"; "a;rm -rf src"; "$(id)"; "x y" ]) text)
        (fun (gen, dialect, name, sql) ->
          let real = project () in
          let before = tree real in
          let log = Result.get_ok (Log.open_ ~dir:(Filename.temp_dir "teaide-pbt-command-log" "")) in
          let arguments = `Assoc [ ("gen", `String gen); ("dialect", `String dialect); ("name", `String name); ("sql", `String sql) ] in
          match Project_command.called (found real "gen.generate") arguments with
          | Error why -> Test.fail_report why
          | Ok call -> (
              let order = { Widgets.Terminal_call.command = Project_command.script call; seconds = 20; answer = Typed call } in
              match Lwt_main.run (Widgets.Terminal_call.run log ~session ~widget ~project:real Call_reads order) with
              | Ok (Value.V_json json) ->
                  let field key = Yojson.Safe.Util.member key json in
                  let expected = Printf.sprintf "[-gen][%s][-dialect][%s][-name][%s][-]\n%s" gen dialect name sql in
                  (match (field "stdout", field "stderr", field "exitCode", field "dropped") with
                  | `String out, `String err, `Int 3, `List [ `String "made.txt" ] when out = expected && err = "warned " ^ gen ^ "\n" -> true
                  | _ -> Test.fail_reportf "answered %s" (Yojson.Safe.to_string json))
                  && (tree real = before || Test.fail_report "the project tree changed")
              | Ok _ | Error _ -> Test.fail_report "no JSON answer"));
      Test.make ~name:"D112: a call that does not fit the declaration never runs" ~count:(Pbt.count 50)
        ~print:(fun json -> Yojson.Safe.to_string json)
        Gen.(
          oneof_list
            [
              `Assoc [ ("gen", `String "rust"); ("dialect", `String "sqlite"); ("name", `String "U"); ("sql", `String "") ];
              `Assoc [ ("gen", `String "xml"); ("dialect", `String "sqlite"); ("name", `String "-o/etc/passwd"); ("sql", `String "") ];
              `Assoc [ ("gen", `String "xml"); ("dialect", `String "sqlite"); ("sql", `String "") ];
              `Assoc [ ("gen", `String "xml"); ("dialect", `String "sqlite"); ("name", `String "U"); ("sql", `String ""); ("command", `String "rm -rf ~") ];
              `List [];
            ])
        (fun arguments ->
          let real = project () in
          match Project_command.called (found real "gen.generate") arguments with Error _ -> true | Ok _ -> Test.fail_report "it fit");
      Test.make ~name:"D112: the consent card says a typed command in words, and Always binds to its shape, which the arguments never change"
        ~count:(Pbt.count 30) ~print:Print.(pair string string)
        Gen.(pair (oneof_list [ "xml"; "caml" ]) text)
        (fun (gen, sql) ->
          let real = project () in
          let shape gen sql =
            match Project_command.called (found real "gen.generate") (`Assoc [ ("gen", `String gen); ("dialect", `String "sqlite"); ("name", `String "U"); ("sql", `String sql) ]) with
            | Ok call -> (
                match Project_command.consent call with
                | Command_call { shape; title; choices; input; reach = Call_reads; _ } when title = "gen generate" && choices = [ gen; "sqlite"; "U" ] && input = Some "your query" -> Some shape
                | _ -> None)
            | Error _ -> None
          in
          match (shape gen sql, shape "xml" "") with
          | Some one, Some other when one = other -> true
          | _ -> Test.fail_report "the card's words or its shape moved with the arguments");
      Test.make ~name:"D112: a changing typed command's writes wait for review as the widget's diff" ~count:1 ~print:Fun.id (Gen.return "select 1;")
        (fun sql ->
          let real = project () in
          let before = tree real in
          let log = Result.get_ok (Log.open_ ~dir:(Filename.temp_dir "teaide-pbt-command-log" "")) in
          let command = found real "gen.write" in
          match Project_command.called command (`Assoc [ ("sql", `String sql) ]) with
          | Error why -> Test.fail_report why
          | Ok call ->
              ignore
                (Lwt_main.run
                   (Widgets.Terminal_call.run log ~session ~widget ~project:real (Project_command.reach command)
                      { command = Project_command.script call; seconds = 20; answer = Typed call }));
              List.exists
                (fun (event : Protocol.event) -> match event.body with Diff_staged { author = By_widget _; hunks; _ } -> List.exists (fun (hunk : Protocol.hunk) -> hunk.file = "made.txt") hunks | _ -> false)
                (Log.since log 0)
              && tree real = before);
    ]
