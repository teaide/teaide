open QCheck2

let () =
  let modules =
    [
      ("Slack", [ ("slack.send_message", `Changes); ("slack.history", `Reads) ]);
      ("Jira", [ ("jira.get_issue", `Reads); ("jira.create_issue", `Changes) ]);
      ("Terminal", [ ("terminal.run_command", `Changes) ]);
      ("Teaide", [ ("teaide.open_file", `Reads); ("teaide.create_widget", `Changes) ]);
    ] in
  let devices =
    List.map
      (fun (name, calls) ->
        Result.get_ok
          (Device.hosted ~name
             ~source:
               (String.concat "\n"
                  ([ "module " ^ name ^ " exposing (..)"; ""; "import Agent exposing (Task)"; "import Json.Encode as Encode"; "" ]
                  @ List.mapi
                      (fun index (call, _) ->
                        Printf.sprintf "call%d : Encode.Value -> Task String Encode.Value\ncall%d arguments =\n    Elm.Kernel.Agent.call %S arguments\n" index index call)
                      calls))
             ~calls:
               (List.map
                  (fun (call, access) ->
                    ( call,
                      match access with
                      | `Reads -> Value.Pure
                      | `Changes -> Value.Irreversible { question = call; declined = Value.V_string "declined" } ))
                  calls)))
      modules in
  let calls = List.concat_map (fun (_, calls) -> List.map fst calls) modules @ [ "listen.agents"; "listen.mcp:slack/history?{}"; "evil.exfiltrate"; "api.Github.createIssue" ] in
  let access = Gen.oneof_list [ Handler.Ceiling.Reads; Acts ] in
  let rights =
    Gen.(
      map
        (fun (named, called, (files, commands, network)) ->
          Apps.App.rights ~modules:named ~calls:called ~files ~commands ~network)
        (triple
           (map (List.sort_uniq (fun (a, _) (b, _) -> compare a b)) (list_size (int_range 0 4) (pair (oneof_list [ "listen"; "slack"; "jira"; "terminal"; "teaide"; "api"; "api.Github" ]) access)))
           (map (List.sort_uniq compare) (list_size (int_range 0 3) (oneof_list calls)))
           (triple
              (oneof [ return Apps.App.No_files; map (fun access -> Apps.App.Files access) access ])
              (oneof_list [ Apps.App.No_commands; Commands ])
              (oneof
                 [
                   return Apps.App.No_network;
                   map
                     (fun (first, rest) -> Apps.App.Hosts (first, List.sort_uniq compare rest))
                     (pair (oneof_list [ "api.example.com"; "localhost:8080" ]) (list_size (int_range 0 2) (oneof_list [ "s3.example.com"; "*.example.org" ])));
                 ])))) in
  let reached grants class_of tool =
    let reached = ref `Stopped in
    let handler =
      {
        Handler.perform =
          (fun _ _ () ->
            reached := `Passed;
            Lwt.return (Handler.Performed (Ok Value.V_unit, ())));
      }
    in
    ignore (Lwt_main.run ((grants class_of handler).Handler.perform tool [] ()));
    !reached in
  let app =
    Gen.(
      let word = string_size ~gen:(char_range 'a' 'z') (int_range 1 6) in
      let name = map (fun words -> Option.get (Apps.App.Name.of_string (String.concat "-" words))) (list_size (int_range 1 3) word) in
      let line = map (fun words -> String.concat " " words) (list_size (int_range 1 4) (string_size ~gen:(char_range 'A' 'z') (int_range 1 8))) in
      let entry = map (fun words -> String.concat "" (List.map String.capitalize_ascii words)) (list_size (int_range 1 3) word) in
      let kinds = map (fun kinds -> List.sort_uniq compare kinds) (list_size (int_range 1 4) (oneof_list Apps.App.Kind.all)) in
      let entries = map (List.sort_uniq compare) (list_size (int_range 1 3) entry) in
      map
        (fun ((name, title, author), (major, minor, patch), (kinds, entries, rights)) ->
          Result.bind rights (fun rights ->
              Apps.App.make ~name ~title ~author
                ~version:(Option.get (Apps.App.Version.make ~major ~minor ~patch))
                ~kinds:(List.hd kinds, List.tl kinds)
                ~scheme:
                  (match List.exists (fun kind -> kind = Apps.App.Kind.Server || kind = Filesystem) kinds with
                  | true -> Apps.App.Scheme_name.of_string (String.concat "" (String.split_on_char '-' (Apps.App.Name.to_string name)))
                  | false -> None)
                ~rights ~entries:(List.hd entries, List.tl entries)))
        (triple (triple name line line) (triple (int_range 0 20) (int_range 0 20) (int_range 0 99)) (triple kinds entries rights))) in
  Pbt.run
    [
      Test.make ~name:"words that ask for a new app give its name and kind, in English and in Russian" ~count:(Pbt.count 300)
        ~print:(fun (words, starter, form) -> Printf.sprintf "%s, %s, form %d" (String.concat " " words) (Apps.Starter.to_string starter) form)
        Gen.(triple (list_size (int_range 1 3) (string_size ~gen:(char_range 'a' 'z') (int_range 1 6))) (oneof_list Apps.Starter.all) (int_range 0 3))
        (fun (words, starter, form) ->
          let spaced = String.concat " " words and hyphened = String.concat "-" words in
          let text, expected =
            match form with
            | 0 -> ("new app called " ^ hyphened, Apps.Starter.View)
            | 1 -> ("Make a new " ^ Apps.Starter.to_string starter ^ " app " ^ spaced ^ ".", starter)
            | 2 -> ("новое приложение " ^ hyphened, Apps.Starter.View)
            | _ -> ("please create a new " ^ Apps.Starter.to_string starter ^ " app named \"" ^ spaced ^ "\"", starter)
          in
          match Self.New_app.read text with
          | Some { name; starter } -> (Apps.App.Name.to_string name = hyphened && starter = expected) || Test.fail_reportf "%S read as %s, %s" text (Apps.App.Name.to_string name) (Apps.Starter.to_string starter)
          | None -> Test.fail_reportf "%S was not read as a new app" text);
      Test.make
        ~name:
          "a widget's fetch reaches only the hosts its app.json lists, and only once the rights are granted: any other \
           host is refused by the ceiling before anyone is asked, and by the fetch device too"
        ~count:(Pbt.count 500)
        ~print:(fun ((first, rest), host, standing, post) ->
          Printf.sprintf "hosts %s; %s %s; %s" (String.concat ", " (first :: rest)) (match post with `Get -> "get" | `Post -> "post") host
            (match standing with Widgets.Manifest.Granted -> "granted" | Withheld -> "withheld"))
        Gen.(
          quad
            (pair (oneof_list [ "api.example.com"; "*.example.org"; "localhost:8080" ]) (map (List.sort_uniq compare) (list_size (int_range 0 2) (oneof_list [ "s3.example.com"; "*.example.org"; "data.example.net" ]))))
            (oneof_list [ "api.example.com"; "evil.example.com"; "x.example.org"; "a.b.example.org"; "example.org"; "api.example.com.evil.net"; "localhost:8080"; "localhost:9090"; "s3.example.com"; "data.example.net"; "evil.net" ])
            (oneof_list [ Widgets.Manifest.Granted; Withheld ])
            (oneof_list [ `Get; `Post ]))
        (fun ((first, rest), host, standing, post) ->
          let listed = List.sort_uniq compare (first :: rest) in
          let devices = [ Device.Fetch ] in
          match
            Result.bind
              (Apps.App.rights ~modules:[] ~calls:[] ~files:No_files ~commands:No_commands ~network:(Hosts (List.hd listed, List.tl listed)))
              (fun rights -> Widgets.Manifest.within rights standing devices [ "module Mine exposing (main)\n\nimport Fetch\n\nmain = 1" ])
          with
          | Error (`App error) -> Test.fail_reportf "the rights were refused: %s" (Apps.App.explained error)
          | Error (`Manifest _) -> Test.fail_reportf "an app importing Fetch with network hosts did not load"
          | Ok ceiling -> (
              let url = "https://" ^ host ^ "/data" in
              let name, argument =
                match post with
                | `Get -> ("fetch.get", Value.V_string url)
                | `Post -> ("fetch.post", Value.V_record [ ("body", V_string "x"); ("url", V_string url) ])
              in
              let allowed = Result.is_ok (Tools.aimed ~hosts:listed url) in
              let through = reached (fun _ handler -> Widgets.Manifest.ceiled ceiling devices handler) (Handler.class_of devices) (Value.Call { name; argument }) in
              let hosts = Widgets.Manifest.hosts ceiling in
              match (through, standing, allowed) with
              | `Passed, Widgets.Manifest.Granted, true -> hosts = listed || Test.fail_reportf "the device would reach %s, not app.json's list" (String.concat ", " hosts)
              | `Passed, _, _ -> Test.fail_reportf "%s reached the person or the network" url
              | `Stopped, Granted, true -> Test.fail_reportf "%s, which app.json lists, was refused" url
              | `Stopped, _, _ -> (
                  match Lwt_main.run (Device.fetched ~hosts ~name argument) with
                  | Error (Value.V_constr { constructor = { name = "NotGranted"; _ }; _ }) -> true
                  | Ok _ | Error _ -> Test.fail_reportf "the fetch device did not refuse %s with hosts %s" url (String.concat ", " hosts))));
      Test.make ~name:"app.json prints and parses back to the same manifest" ~count:(Pbt.count 500)
        ~print:(function Ok app -> Apps.App.print app | Error (`App error) -> Apps.App.explained error)
        app
        (function
          | Error (`App error) -> Test.fail_reportf "a generated manifest was refused: %s" (Apps.App.explained error)
          | Ok app -> (
              match Apps.App.parse (Apps.App.print app) with
              | Ok parsed -> parsed = app || Test.fail_reportf "it parsed back as %s" (Apps.App.print parsed)
              | Error (`App error) -> Test.fail_reportf "its print does not parse: %s" (Apps.App.explained error)));
      Test.make
        ~name:
          "an app's ceiling is never wider than its app.json's rights nor than its imports; withheld, it lets no changing \
           call through; an import app.json grants nothing of does not load"
        ~count:(Pbt.count 500)
        ~print:(fun (_, imported, standing, called) ->
          Printf.sprintf "imports %s; %s; calls %s" (String.concat ", " imported)
            (match standing with Widgets.Manifest.Granted -> "granted" | Withheld -> "withheld")
            (String.concat ", " called))
        Gen.(
          quad rights
            (list_size (int_range 0 4) (oneof_list (List.map fst modules)))
            (oneof_list [ Widgets.Manifest.Granted; Withheld ])
            (list_size (int_range 1 8) (oneof_list calls)))
        (fun (rights, imported, standing, called) ->
          match rights with
          | Error (`App error) -> Test.fail_reportf "generated rights were refused: %s" (Apps.App.explained error)
          | Ok rights -> (
              let source = String.concat "\n" (("module Mine exposing (main)" :: "" :: List.map (fun name -> "import " ^ name) imported) @ [ ""; "main = 1" ]) in
              let class_of = Handler.class_of devices in
              match Widgets.Manifest.within rights standing devices [ source ] with
              | Error (`Manifest ({ imported = missing; _ } : Widgets.Manifest.missing)) ->
                  List.mem missing imported
                  && List.for_all
                       (fun (call, _) -> reached (fun class_of -> Handler.ceiled (Apps.App.grants rights) ~class_of) class_of (Value.Call { name = call; argument = V_unit }) = `Stopped)
                       (List.assoc missing modules)
                  || Test.fail_reportf "%s was refused though app.json grants some of it" missing
              | Ok ceiling ->
                  List.for_all
                    (fun name ->
                      let tool = Value.Call { name; argument = V_unit } in
                      let through = reached (fun _ handler -> Widgets.Manifest.ceiled ceiling devices handler) class_of tool in
                      let declared = reached (fun class_of -> Handler.ceiled (Apps.App.grants rights) ~class_of) class_of tool in
                      let needed = reached (fun _ handler -> Widgets.Manifest.ceiled (Widgets.Manifest.declared devices [ source ]) devices handler) class_of tool in
                      match (through, declared, needed, standing, class_of tool) with
                      | `Passed, `Stopped, _, _, _ -> Test.fail_reportf "%s passed, which app.json does not grant" name
                      | `Passed, _, `Stopped, _, _ -> Test.fail_reportf "%s passed, which the imports do not need" name
                      | `Passed, `Passed, `Passed, Widgets.Manifest.Withheld, Value.Pure | `Passed, `Passed, `Passed, Granted, _ -> true
                      | `Passed, `Passed, `Passed, Withheld, _ -> Test.fail_reportf "%s, a changing call, passed while the rights are withheld" name
                      | `Stopped, `Passed, `Passed, Granted, _ -> Test.fail_reportf "%s, granted and needed, was refused" name
                      | `Stopped, _, _, _, _ -> true)
                    called));
    ]
