open QCheck2

let () =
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
  let proposal =
    Gen.(
      let word = string_size ~gen:(char_range 'a' 'z') (int_range 1 8) in
      let* name = map (String.concat ".") (list_size (int_range 1 3) word) in
      let* choices = list_size (int_range 0 3) (pair word (list_size (int_range 1 4) word)) in
      let* worded = option word in
      let* input = option word in
      let* literals = list_size (int_range 0 4) (oneof [ word; map (fun w -> "-" ^ w) word; return "-" ]) in
      let* reach = oneof_list [ "reads"; "changes" ] in
      let* seconds = int_range 1 600 in
      let choices = List.mapi (fun at (key, words) -> (Printf.sprintf "c%d%s" at key, `List [ `String "choice"; `List (List.map (fun w -> `String w) words) ])) choices in
      let words = Option.fold ~none:[] ~some:(fun about -> [ ("w", `List [ `String "word"; `String about ]) ]) worded in
      let inputs = Option.fold ~none:[] ~some:(fun noun -> [ ("i", `List [ `String "input"; `String noun ]) ]) input in
      let slots = List.map (fun (key, _) -> "{" ^ key ^ "}") (choices @ words) in
      return
        (`Assoc
           [
             ("name", `String name);
             ( "entry",
               `Assoc
                 [
                   ("title", `String (name ^ " run"));
                   ("about", `String "Runs the tool.");
                   ("program", `String "tools/run.sh");
                   ("arguments", `List (List.map (fun a -> `String a) (literals @ slots)));
                   ("parameters", `Assoc (choices @ words @ inputs));
                   ("reach", `String reach);
                   ("seconds", `Int seconds);
                 ] );
           ]))
  in
  let bytes real = In_channel.with_open_bin (Filename.concat real ".teaide/commands.json") In_channel.input_all in
  let name_of json = Yojson.Safe.Util.(to_string (member "name" json)) in
  let with_entry json field value =
    Yojson.Safe.Util.(
      `Assoc
        (List.map (fun (key, v) -> match key with "entry" -> (key, `Assoc (List.map (fun (k, x) -> match k = field with true -> (k, value) | false -> (k, x)) (to_assoc v))) | _ -> (key, v)) (to_assoc json)))
  in
  let contains text part =
    let rec from at = at + String.length part <= String.length text && (String.sub text at (String.length part) = part || from (at + 1)) in
    from 0
  in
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
      Test.make ~name:"D112 amended 2026-12-21: a proposal the core writes reads back as the command proposed, and every command declared before stays as it was"
         ~count:(Pbt.count 60) ~print:Yojson.Safe.to_string proposal (fun json ->
           let real = project () in
           let tools project = List.map (fun command -> (Project_command.name command, (Project_command.tool command).schema, (Project_command.tool command).about)) (Result.get_ok (Project_command.declared ~project)) in
           let before = tools real in
           match Project_command.proposed json with
           | Error why -> Test.fail_reportf "a fitting proposal was refused: %s" why
           | Ok proposal -> (
               match Project_command.written ~project:real proposal with
               | Error why -> Test.fail_reportf "not written: %s" why
               | Ok command ->
                   let after = tools real in
                   let one = Project_command.tool command and proposed = Project_command.tool (Project_command.proposed_command proposal) in
                   (List.filter (fun (name, _, _) -> name <> name_of json) after = before || Test.fail_report "a command declared before changed")
                   && (List.exists (fun (name, schema, about) -> name = name_of json && schema = one.schema && about = one.about) after || Test.fail_report "the new command did not read back")
                   && ((one.schema, one.about) = (proposed.schema, proposed.about) || Test.fail_report "what reads back is not what was proposed")
                   && (match Project_command.written ~project:real proposal with Error _ -> true | Ok _ -> Test.fail_report "the same name was written twice")
                   &&
                   let fresh = Unix.realpath (Filename.temp_dir "teaide-pbt-proposal" "") in
                   match Project_command.written ~project:fresh proposal with
                   | Ok _ -> List.map (fun (name, _, _) -> name) (tools fresh) = [ name_of json ] || Test.fail_report "a project with no file did not get one"
                   | Error why -> Test.fail_reportf "a project with no file: %s" why));
      Test.make ~name:"D112 amended 2026-12-21: a proposal that does not fit a declaration is refused, and a refused write leaves the file byte for byte"
         ~count:(Pbt.count 60) ~print:Yojson.Safe.to_string
         Gen.(
           let* json = proposal in
           oneof_list
             [
               with_entry json "arguments" (`List [ `String "{nowhere}" ]);
               with_entry json "seconds" (`Int 0);
               with_entry json "seconds" (`Int 601);
               with_entry json "reach" (`String "deletes");
               with_entry json "parameters" (`Assoc [ ("a", `List [ `String "input"; `String "x" ]); ("b", `List [ `String "input"; `String "y" ]) ]);
               with_entry (with_entry json "parameters" (`Assoc [ ("a", `List [ `String "input"; `String "x" ]) ])) "arguments" (`List [ `String "{a}" ]);
               with_entry json "parameters" (`Assoc [ ("a", `List [ `String "choice"; `List [] ]) ]);
               with_entry (with_entry json "parameters" (`Assoc [ ("a", `List [ `String "choice"; `List [ `String "x" ] ]) ])) "arguments" (`List []);
               with_entry json "program" (`Int 1);
               `Assoc [ ("name", `String "Upper.Case"); ("entry", Yojson.Safe.Util.member "entry" json) ];
               `Assoc [ ("entry", Yojson.Safe.Util.member "entry" json) ];
               `List [];
             ])
         (fun json ->
           match Project_command.proposed json with
           | Ok _ -> Test.fail_report "it was taken"
           | Error _ ->
               let real = project () in
               let before = bytes real in
               let broken = project () in
               Out_channel.with_open_bin (Filename.concat broken ".teaide/commands.json") (fun channel -> output_string channel "{\"commands\": [");
               let fitting = Result.get_ok (Project_command.proposed (Yojson.Safe.from_string {|{"name": "gen.generate", "entry": {"title": "t", "about": "a", "program": "p", "arguments": [], "parameters": {}, "reach": "reads", "seconds": 5}}|})) in
               (match Project_command.written ~project:real fitting with Error _ -> bytes real = before | Ok _ -> Test.fail_report "a declared name was replaced")
               && (match Project_command.written ~project:broken fitting with Error _ -> bytes broken = "{\"commands\": [" | Ok _ -> Test.fail_report "a broken file was written over"));
      Test.make ~name:"D112 amended 2026-12-21: the schema a model answers with asks for every field of a declaration" ~count:1 ~print:Fun.id (Gen.return "")
         (fun _ ->
           let schema = Yojson.Basic.to_string Project_command.declaration_jsonschema in
           List.for_all (fun field -> contains schema ("\"" ^ field ^ "\"")) [ "name"; "entry"; "title"; "about"; "program"; "arguments"; "parameters"; "reach"; "seconds"; "choice"; "word"; "input" ]
           || Test.fail_reportf "the schema: %s" schema);
    ]
