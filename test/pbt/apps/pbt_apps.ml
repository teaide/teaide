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
        (fun ((named, called, (files, commands, network)), (people, devices, account)) ->
          Apps.App.rights ~modules:named ~calls:called ~files ~commands ~network ~people ~devices ~account)
        (pair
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
                 ])))
        (triple
           (oneof_list [ Apps.App.No_people; See_people; Invite_people ])
           (oneof_list [ Apps.App.No_devices; See_devices; Pair_devices ])
           (oneof_list [ Apps.App.No_account; See_account; Sign_in_account ])))) in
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
  let seconds = Gen.map (fun seconds -> Option.get (Chat_api.Seconds.of_int seconds)) (Gen.int_range 1 Chat_api.Seconds.most) in
  let chat =
    Gen.(
      let some gen = map (List.sort_uniq compare) (list_size (int_range 0 3) gen) in
      let word = string_size ~gen:(char_range 'a' 'z') (int_range 1 6) in
      let opens =
        map2
          (fun kinds views -> List.mapi (fun index subject -> { Apps.App.Chat.subject; view = List.nth views (index mod List.length views) }) kinds)
          (some (oneof_list Chat_api.Subject.kinds))
          (list_size (int_range 1 3) (option word))
      in
      let previews =
        map
          (fun found -> List.sort_uniq (fun (a : Apps.App.Chat.preview) b -> compare (a.subject, a.matching) (b.subject, b.matching)) found)
          (list_size (int_range 0 2)
             (map3
                (fun subject matching height -> { Apps.App.Chat.subject; matching; height = Option.get (Chat_api.Height.of_int height) })
                (oneof_list Chat_api.Subject.kinds)
                (option (oneof_list [ "figma.com/file/*"; "github.com/*/pull/*"; "*.example.org" ]))
                (int_range 1 Chat_api.Height.most)))
      in
      let listening =
        oneof
          [
            return Apps.App.Chat.Deaf;
            map2
              (fun events reading ->
                match events with first :: rest -> Apps.App.Chat.Listening { events = (first, rest); reading } | [] -> Apps.App.Chat.Deaf)
              (map (List.sort_uniq compare) (list_size (int_range 1 3) (oneof_list Chat_api.Activity.listens)))
              (oneof_list [ Chat_api.Activity.Blind; Words ]);
          ]
      in
      let appears =
        map3
          (fun inline banner cover ->
            List.filter_map Fun.id
              [ Option.map (fun () -> Chat_api.Appearance.Inline) inline; Option.map (fun () -> Chat_api.Appearance.Banner) banner; Option.map (fun seconds -> Chat_api.Appearance.Cover seconds) cover ])
          (option unit) (option unit) (option seconds)
      in
      map
        (fun ((opens, previews), (listening, appears, acts)) -> Apps.App.Chat.make ~opens ~previews ~listening ~appears ~acts)
        (pair (pair opens previews) (triple listening appears (some (oneof_list [ Apps.App.Chat.Say; Rule_changes ]))))) in
  let bar =
    Gen.(
      oneof
        [
          return Chat_api.Bar.No_bar;
          map2 (fun time reach -> Chat_api.Bar.Bar { time; reach }) (oneof_list [ Chat_api.Bar.No_time; Active_time ]) (oneof_list [ Chat_api.Bar.In_bar_only; Above_apps ]);
        ]) in
  let app =
    Gen.(
      let word = string_size ~gen:(char_range 'a' 'z') (int_range 1 6) in
      let name = map (fun words -> Option.get (Apps.App.Name.of_string (String.concat "-" words))) (list_size (int_range 1 3) word) in
      let line = map (fun words -> String.concat " " words) (list_size (int_range 1 4) (string_size ~gen:(char_range 'A' 'z') (int_range 1 8))) in
      let entry = map (fun words -> String.concat "" (List.map String.capitalize_ascii words)) (list_size (int_range 1 3) word) in
      let kinds = map (fun kinds -> List.sort_uniq compare kinds) (list_size (int_range 1 4) (oneof_list Apps.App.Kind.all)) in
      let entries = map (List.sort_uniq compare) (list_size (int_range 1 3) entry) in
      map
        (fun ((name, title, author), (major, minor, patch), (kinds, entries, (rights, (chat, bar)))) ->
          Result.bind rights (fun rights ->
              Result.bind chat (fun chat ->
              Apps.App.make ~name ~title ~author
                ~version:(Option.get (Apps.App.Version.make ~major ~minor ~patch))
                ~kinds:(List.hd kinds, List.tl kinds)
                ~scheme:
                  (match List.exists (fun kind -> kind = Apps.App.Kind.Server || kind = Filesystem) kinds with
                  | true -> Apps.App.Scheme_name.of_string (String.concat "" (String.split_on_char '-' (Apps.App.Name.to_string name)))
                  | false -> None)
                ~rights ~server:None ~chat ~bar ~entries:(List.hd entries, List.tl entries))))
        (triple (triple name line line) (triple (int_range 0 20) (int_range 0 20) (int_range 0 99)) (triple kinds entries (pair rights (pair chat bar))))) in
  Pbt.run
    [
      Test.make ~name:"a call to make an app written from its type reads back the same, and one that names no kind starts a panel" ~count:(Pbt.count 200)
        Gen.(pair Pbt.utf8 (oneof_list Apps.Starter.all))
        (fun (name, kind) ->
          let asked = { Widgets.Scaffold.name; kind } in
          Widgets.Scaffold.ordered_of_json (Widgets.Scaffold.ordered_to_json asked) = asked
          && Widgets.Scaffold.ordered_of_json (`Assoc [ ("name", `String name) ]) = { asked with kind = View }
          && Widgets.Scaffold.ordered_of_json (`Assoc [ ("name", `String name); ("kind", `String (Apps.Starter.to_string kind)) ]) = asked);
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
              (Apps.App.rights ~modules:[] ~calls:[] ~files:No_files ~commands:No_commands ~network:(Hosts (List.hd listed, List.tl listed)) ~people:No_people ~devices:No_devices ~account:No_account)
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
      Test.make
        ~name:
          "an app.json server reads only from one registry, pinned to an exact version, and runs that version with its \
           arguments; it prints and parses back the same"
        ~count:(Pbt.count 500)
        ~print:(fun (registries, version, args, network, browser, files) ->
          Printf.sprintf "%s %s args [%s] %s %s %s" (String.concat "+" (List.map fst registries)) version (String.concat " " args)
            (Yojson.Safe.to_string network) browser files)
        Gen.(
          map
            (fun ((registries, version, args), (network, browser, files)) -> (registries, version, args, network, browser, files))
            (pair
               (triple
                  (map (List.sort_uniq compare) (list_size (int_range 0 2) (oneof_list [ ("npm", "@playwright/mcp"); ("pypi", "mcp-server-time"); ("npm", "Bad Name") ])))
                  (oneof_list [ "0.0.86"; "2026.12.5"; "1.2"; "latest"; "^1.0.0"; "1.0.0-beta"; "1.0" ])
                  (list_size (int_range 0 3) (oneof_list [ "--headless"; "--output-dir"; "output"; ""; "a\000b" ])))
               (triple
                  (oneof_list [ `String "none"; `String "any"; `Assoc [ ("hosts", `List [ `String "context7.com" ]) ]; `Assoc [ ("hosts", `List []) ]; `String "some" ])
                  (oneof_list [ "none"; "headless"; "headed" ])
                  (oneof_list [ "none"; "data"; "home" ]))))
        (fun (registries, version, args, network, browser, files) ->
          let manifest =
            `Assoc
              [
                ("name", `String "probe");
                ("title", `String "Probe");
                ("version", `String "1.0.0");
                ("author", `String "teaide");
                ("kinds", `List [ `String "view" ]);
                ("rights", `Assoc [ ("modules", `Assoc [ ("probe", `String "reads") ]); ("calls", `List []); ("files", `String "none"); ("commands", `String "none"); ("network", `String "none") ]);
                ( "server",
                  `Assoc
                    ((("name", `String "probe") :: List.map (fun (registry, package) -> (registry, `String package)) registries)
                    @ [ ("version", `String version); ("args", `List (List.map (fun arg -> `String arg) args)); ("network", network); ("browser", `String browser); ("files", `String files) ]) );
                ("entries", `List [ `String "Probe" ]);
              ]
          in
          let pinned =
            match String.split_on_char '.' version with
            | [ _; _; _ ] as parts -> List.for_all (fun part -> part <> "" && String.for_all (function '0' .. '9' -> true | _ -> false) part) parts
            | _ -> false
          in
          let sound =
            (match registries with [ (_, package) ] -> package <> "Bad Name" | _ -> false)
            && pinned
            && List.for_all (fun arg -> arg <> "" && not (String.contains arg '\000')) args
            && (match network with `String ("none" | "any") -> true | `Assoc [ ("hosts", `List (_ :: _)) ] -> true | _ -> false)
            && browser <> "headed" && files <> "home"
          in
          match (Apps.App.parse (Yojson.Safe.to_string manifest), sound) with
          | Error _, false -> true
          | Ok _, false -> Test.fail_report "an unpinned or misshaped server was read"
          | Error (`App error), true -> Test.fail_reportf "a sound server was refused: %s" (Apps.App.explained error)
          | Ok app, true -> (
              match (app.server, registries) with
              | None, _ -> Test.fail_report "the server was dropped"
              | Some server, [ (registry, package) ] -> (
                  (match server.program with
                  | Remote _ -> Test.fail_report "a package was read as a remote server"
                  | Local local ->
                      (Apps.App.Server.registry_name local.registry, local.package, Apps.App.Version.to_string local.version, local.args) = (registry, package, version, args)
                      || Test.fail_reportf "it runs %s %s %s" local.package (Apps.App.Version.to_string local.version) (String.concat " " local.args))
                  &&
                  match Apps.App.parse (Apps.App.print app) with
                  | Ok again -> again = app || Test.fail_reportf "it parsed back as %s" (Apps.App.print again)
                  | Error (`App error) -> Test.fail_reportf "its print does not parse: %s" (Apps.App.explained error))
              | Some _, _ -> Test.fail_report "two registries were read"));
      Test.make
        ~name:
          "an app.json server's secrets are distinct variable names and its uses distinct folders under ~/ with no . or ..; \
           anything else is refused, and what is read prints and parses back the same"
        ~count:(Pbt.count 500)
        ~print:(fun (secrets, uses) -> Printf.sprintf "secrets [%s] uses [%s]" (String.concat " " secrets) (String.concat " " uses))
        Gen.(
          pair
            (list_size (int_range 0 3) (oneof_list [ "NETLIFY_PERSONAL_ACCESS_TOKEN"; "PGPASSWORD"; "lower_case"; "1TOKEN"; ""; "A-B"; "GITHUB_TOKEN" ]))
            (list_size (int_range 0 3) (oneof_list [ "~/.aws"; "~/.kube/config"; "~/.config/gcloud"; "/etc/passwd"; "~/../x"; "~/./a"; "~/"; "~/a//b"; "~/.azure" ])))
        (fun (secrets, uses) ->
          let manifest =
            `Assoc
              [
                ("name", `String "probe"); ("title", `String "Probe"); ("version", `String "1.0.0"); ("author", `String "teaide");
                ("kinds", `List [ `String "view" ]);
                ("rights", `Assoc [ ("modules", `Assoc [ ("probe", `String "reads") ]); ("calls", `List []); ("files", `String "none"); ("commands", `String "none"); ("network", `String "none") ]);
                ( "server",
                  `Assoc
                    [
                      ("name", `String "probe"); ("npm", `String "@netlify/mcp"); ("version", `String "1.0.0");
                      ("secrets", `List (List.map (fun secret -> `String secret) secrets)); ("uses", `List (List.map (fun path -> `String path) uses));
                    ] );
                ("entries", `List [ `String "Probe" ]);
              ]
          in
          let distinct items = List.length (List.sort_uniq compare items) = List.length items in
          let sound =
            distinct secrets && distinct uses
            && List.for_all (fun secret -> List.mem secret [ "NETLIFY_PERSONAL_ACCESS_TOKEN"; "PGPASSWORD"; "GITHUB_TOKEN" ]) secrets
            && List.for_all (fun path -> List.mem path [ "~/.aws"; "~/.kube/config"; "~/.config/gcloud"; "~/.azure" ]) uses
          in
          match (Apps.App.parse (Yojson.Safe.to_string manifest), sound) with
          | Error _, false -> true
          | Ok _, false -> Test.fail_report "a misshaped secret or folder was read"
          | Error (`App error), true -> Test.fail_reportf "sound secrets and folders were refused: %s" (Apps.App.explained error)
          | Ok app, true -> (
              (match Option.map (fun (server : Apps.App.Server.t) -> server.program) app.server with
              | Some (Local local) -> (local.secrets, local.uses) = (secrets, uses) || Test.fail_report "the secrets or folders changed on reading"
              | Some (Remote _) | None -> Test.fail_report "the package was not read")
              &&
              match Apps.App.parse (Apps.App.print app) with
              | Ok again -> again = app || Test.fail_reportf "it parsed back as %s" (Apps.App.print again)
              | Error (`App error) -> Test.fail_reportf "its print does not parse: %s" (Apps.App.explained error)));
      Test.make
        ~name:
          "a remote app.json server is an https address with a sign-in (oauth, none or a token variable) and nothing of a \
           package; its host is the address's, and it prints and parses back the same"
        ~count:(Pbt.count 500)
        ~print:(fun (url, sign_in, extra) -> Printf.sprintf "%s %s %s" url (Yojson.Safe.to_string sign_in) (String.concat "," (List.map fst extra)))
        Gen.(
          triple
            (map2 (fun scheme (host, path) -> scheme ^ host ^ path)
               (oneof_list [ "https://"; "http://"; "" ])
               (pair (oneof_list [ "mcp.linear.app"; "api.githubcopilot.com"; "Bad Host"; "user@mcp.notion.com"; "" ]) (oneof_list [ "/mcp"; ""; "/mcp/"; "/mcp?tools=all"; "/mcp#x" ])))
            (oneof_list [ `String "oauth"; `String "none"; `Assoc [ ("token", `String "GITHUB_PERSONAL_ACCESS_TOKEN") ]; `Assoc [ ("token", `String "lower") ]; `String "password"; `Null ])
            (list_size (int_range 0 1) (oneof_list [ ("version", `String "1.0.0"); ("args", `List []); ("network", `String "any"); ("secrets", `List []) ])))
        (fun (url, sign_in, extra) ->
          let manifest =
            `Assoc
              [
                ("name", `String "probe"); ("title", `String "Probe"); ("version", `String "1.0.0"); ("author", `String "teaide");
                ("kinds", `List [ `String "view" ]);
                ("rights", `Assoc [ ("modules", `Assoc [ ("probe", `String "reads") ]); ("calls", `List []); ("files", `String "none"); ("commands", `String "none"); ("network", `String "none") ]);
                ("server", `Assoc ([ ("name", `String "probe"); ("url", `String url) ] @ (match sign_in with `Null -> [] | given -> [ ("sign_in", given) ]) @ extra));
                ("entries", `List [ `String "Probe" ]);
              ]
          in
          let host = List.find_opt (fun host -> String.starts_with ~prefix:("https://" ^ host) url) [ "mcp.linear.app"; "api.githubcopilot.com" ] in
          let wanted : Apps.App.Server.sign_in option =
            match sign_in with
            | `String "oauth" -> Some Oauth
            | `String "none" -> Some Anonymous
            | `Assoc [ ("token", `String "GITHUB_PERSONAL_ACCESS_TOKEN") ] -> Some (Token "GITHUB_PERSONAL_ACCESS_TOKEN")
            | _ -> None
          in
          let sound = Option.is_some host && Option.is_some wanted && extra = [] && not (String.contains url '#') in
          match (Apps.App.parse (Yojson.Safe.to_string manifest), sound) with
          | Error _, false -> true
          | Ok _, false -> Test.fail_report "a misshaped remote server was read"
          | Error (`App error), true -> Test.fail_reportf "a sound remote server was refused: %s" (Apps.App.explained error)
          | Ok app, true -> (
              (match Option.map (fun (server : Apps.App.Server.t) -> server.program) app.server with
              | Some (Remote remote) ->
                  (Some remote.host, Some remote.sign_in, remote.url) = (host, wanted, url) || Test.fail_reportf "it reads as %s at %s" remote.url remote.host
              | Some (Local _) | None -> Test.fail_report "the remote server was not read")
              &&
              match Apps.App.parse (Apps.App.print app) with
              | Ok again -> again = app || Test.fail_reportf "it parsed back as %s" (Apps.App.print again)
              | Error (`App error) -> Test.fail_reportf "its print does not parse: %s" (Apps.App.explained error)));
      Test.make
        ~name:
          "app.json's chat section is strict: an unknown field, a claim made twice, words read without listening, a cover \
           over 60 seconds, a preview over 240 px or an unknown subject is refused with the field named"
        ~count:(Pbt.count 500)
        ~print:(fun (chat, flaw) -> Printf.sprintf "flaw %d in %s" flaw (match chat with Ok _ -> "a chat section" | Error (`App error) -> Apps.App.explained error))
        Gen.(pair chat (int_range 0 6))
        (fun (chat, flaw) ->
          match chat with
          | Error (`App error) -> Test.fail_reportf "a generated chat section was refused: %s" (Apps.App.explained error)
          | Ok _ -> (
              let flawed =
                match flaw with
                | 0 -> `Assoc [ ("listens", `List [ `String "chat.active" ]); ("watches", `List []) ]
                | 1 -> `Assoc [ ("opens", `List [ `Assoc [ ("subject", `String "file.changed") ]; `Assoc [ ("subject", `String "file.changed"); ("as", `String "diff") ] ]) ]
                | 2 -> `Assoc [ ("reads", `String "words") ]
                | 3 -> `Assoc [ ("listens", `List [ `String "chat.active" ]); ("appears", `List [ `Assoc [ ("cover", `Assoc [ ("seconds", `Int (61 + flaw)) ]) ] ]) ]
                | 4 -> `Assoc [ ("previews", `List [ `Assoc [ ("subject", `String "link"); ("height", `Int 241) ] ]) ]
                | 5 -> `Assoc [ ("opens", `List [ `Assoc [ ("subject", `String "file.deleted") ] ]) ]
                | _ -> `Assoc [ ("appears", `List [ `String "inline"; `String "inline" ]) ]
              in
              let manifest =
                `Assoc
                  [
                    ("name", `String "eyes"); ("title", `String "Eyes"); ("version", `String "0.1.0"); ("author", `String "someone");
                    ("kinds", `List [ `String "view" ]); ("chat", flawed); ("entries", `List [ `String "Eyes" ]);
                  ]
              in
              match Apps.App.of_json manifest with
              | Ok _ -> Test.fail_reportf "flaw %d was let through" flaw
              | Error (`App (Unknown field | Missing field | Misshaped { field; _ } | Repeated { field; _ })) ->
                  String.starts_with ~prefix:"chat." field || Test.fail_reportf "flaw %d was refused naming %s" flaw field
              | Error (`App (Not_json _)) -> Test.fail_report "valid JSON was read as not JSON"));
      Test.make
        ~name:"a widget without the right to read words never receives them: no event it is fed carries a turn's text"
        ~count:(Pbt.count 1000)
        ~print:(fun (listening, words, minutes, phase) ->
          Printf.sprintf "%s; %S; %d minutes; %s" (String.concat ", " (List.map Chat_api.Activity.listen_to_string listening)) words minutes
            (match phase with Chat_api.Activity.Started -> "started" | Finished -> "finished"))
        Gen.(
          quad
            (map (List.sort_uniq compare) (list_size (int_range 0 3) (oneof_list Chat_api.Activity.listens)))
            (map (fun text -> "secret " ^ text) (string_size ~gen:printable (int_range 0 40)))
            (int_range 0 600)
            (oneof_list [ Chat_api.Activity.Started; Finished ]))
        (fun (listening, words, minutes, phase) ->
          let turn = { Chat_api.Activity.number = 7; chat = Protocol.Goal_session { goal = Goal_id "g1" }; phase; words } in
          let activity = { Chat_api.Activity.chat = Some (Protocol.Thread_session { conversation = Conversation_id "c1" }); minutes; turn = Some turn } in
          let rec strings (json : Yojson.Safe.t) =
            match json with
            | `String text -> [ text ]
            | `Assoc members -> List.concat_map (fun (key, value) -> key :: strings value) members
            | `List items -> List.concat_map strings items
            | _ -> []
          in
          let blind = strings (Chat_api.Activity.fed Blind listening activity) in
          let heard = strings (Chat_api.Activity.fed Words listening activity) in
          let told = match phase with Started -> List.mem Chat_api.Activity.Turn_started listening | Finished -> List.mem Chat_api.Activity.Turn_finished listening in
          (not (List.exists (fun text -> text = "words" || String.starts_with ~prefix:"secret " text) blind))
          || Test.fail_reportf "a blind widget was fed %s" (String.concat " | " blind)
          &&
          match told with
          | true -> List.mem words heard || Test.fail_report "a widget that reads words did not get the turn's"
          | false -> (not (List.mem words heard)) || Test.fail_report "a turn it does not listen to reached it");
      Test.make
        ~name:"a cover never lasts longer than the person granted, and a widget appears only where app.json lets it"
        ~count:(Pbt.count 1000)
        ~print:(fun (places, asked) ->
          Printf.sprintf "granted %s; asked %s"
            (String.concat ", "
               (List.map (function Chat_api.Appearance.Inline -> "inline" | Banner -> "banner" | Cover seconds -> Printf.sprintf "cover %d" (Chat_api.Seconds.to_int seconds)) places))
            (match asked with Chat_api.Appearance.Asked_inline -> "inline" | Asked_banner -> "banner" | Asked_cover seconds -> Printf.sprintf "cover %d" seconds | Waits_in_bar -> "waits in the bar" | Asks_from_bar -> "asks from the bar"))
        Gen.(
          pair
            (list_size (int_range 0 3) (oneof [ return Chat_api.Appearance.Inline; return Chat_api.Appearance.Banner; map (fun seconds -> Chat_api.Appearance.Cover seconds) seconds ]))
            (oneof [ return Chat_api.Appearance.Asked_inline; return Chat_api.Appearance.Asked_banner; map (fun seconds -> Chat_api.Appearance.Asked_cover seconds) (int_range (-5) 600) ]))
        (fun (places, asked) ->
          let grant = List.find_map (function Chat_api.Appearance.Cover seconds -> Some (Chat_api.Seconds.to_int seconds) | Inline | Banner -> None) places in
          match (Chat_api.Appearance.granted places No_bar asked, asked) with
          | Some (Appears_cover { seconds }), Asked_cover _ ->
              Option.fold ~none:false ~some:(fun grant -> seconds >= 1 && seconds <= grant) grant || Test.fail_reportf "it covers for %d seconds" seconds
          | Some Appears_inline, Asked_inline -> List.mem Chat_api.Appearance.Inline places || Test.fail_report "inline appeared without the grant"
          | Some Appears_banner, Asked_banner -> List.mem Chat_api.Appearance.Banner places || Test.fail_report "a banner appeared without the grant"
          | Some _, _ -> Test.fail_report "it appeared somewhere it did not ask for"
          | None, (Waits_in_bar | Asks_from_bar) -> true
          | None, Asked_cover _ -> Option.is_none grant || Test.fail_report "a granted cover did not show"
          | None, Asked_inline -> (not (List.mem Chat_api.Appearance.Inline places)) || Test.fail_report "a granted card did not show"
          | None, Asked_banner -> (not (List.mem Chat_api.Appearance.Banner places)) || Test.fail_report "a granted banner did not show");
      Test.make
        ~name:"a widget is in the bar only with the bar's right, and above any app only when it asks and app.json says above"
        ~count:(Pbt.count 200)
        Gen.(pair bar (oneof_list [ Chat_api.Appearance.Waits_in_bar; Asks_from_bar ]))
        (fun (bar, asked) ->
          match (Chat_api.Appearance.granted [ Inline; Banner ] bar asked, bar, asked) with
          | None, No_bar, _ | Some Appears_above, Bar { reach = Above_apps; _ }, Asks_from_bar | Some Appears_in_bar, Bar _, Waits_in_bar | Some Appears_in_bar, Bar { reach = In_bar_only; _ }, _ -> true
          | _ -> Test.fail_report "the bar showed what was not granted");
      Test.make
        ~name:"time in TeaIDE is the time between a window's words, at most a lease for each silence; a countdown keeps its moment while \
               they come, stands while they do not, and is over once that much time was spent"
        ~count:(Pbt.count 500)
        ~print:(fun (gaps, seconds) -> Printf.sprintf "%d s; %s" seconds (String.concat " " (List.map string_of_int gaps)))
        Gen.(pair (list_size (int_range 1 30) (oneof [ int_range 0 19; int_range 0 19; int_range 20 400 ])) (int_range 1 400))
        (fun (gaps, seconds) ->
          let seconds = float_of_int seconds and start = 1000. in
          let first = Chat_api.Stay.beat Chat_api.Stay.unseen ~at:start in
          let _, _, stay, spent, _ =
            List.fold_left
              (fun (number, at, stay, spent, until) gap ->
                let gap = float_of_int gap in
                let now = at +. gap in
                let standing = Chat_api.Stay.countdown stay ~from:0. ~seconds ~at:now in
                let spent = spent +. Float.min Chat_api.Stay.lease gap in
                let kept =
                  match (standing, until) with
                  | Over, _ ->
                      if spent >= seconds then None else Test.fail_reportf "over at word %d after %.0f s" number spent
                  | Paused { left }, _ ->
                      if gap >= Chat_api.Stay.lease && Float.equal left (seconds -. spent) then None else Test.fail_reportf "stands at word %d with %.0f s left" number left
                  | Counting { until = moment }, Some (held : float) when not (Float.equal moment held) -> Test.fail_reportf "the moment moved at word %d" number
                  | Counting { until = moment }, _ -> if gap < Chat_api.Stay.lease && spent < seconds then Some moment else Test.fail_reportf "still counts at word %d" number
                in
                (number + 1, now, Chat_api.Stay.beat stay ~at:now, spent, kept))
              (1, start, first, 0., None) gaps
          in
          let at = start +. float_of_int (List.fold_left ( + ) 0 gaps) in
          Float.equal (Chat_api.Stay.spent stay ~at) spent || Test.fail_reportf "%.0f s spent, not %.0f" (Chat_api.Stay.spent stay ~at) spent);
      Test.make ~name:"an app that asks for any right lists only what it asks for, never a right it leaves out" ~count:(Pbt.count 500)
        ~print:(function Ok app -> Apps.App.print app | Error (`App error) -> Apps.App.explained error)
        app
        (function
          | Error _ -> true
          | Ok app -> ( match (Apps.App.access app).rows with [] -> true | rows -> List.length (Apps.App.lines app) = List.length rows));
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
      (let shipped_json =
         {|{ "name": "devices", "title": "Your devices", "version": "0.1.0", "author": "teaide", "kinds": [ "view" ], "rights": { "modules": {}, "calls": [], "files": "none", "commands": "none", "network": "none", "devices": "reach", "account": "sign-in" }, "entries": [ "Devices" ] }|}
       and shipped_elm = "module Devices exposing (main)\n" in
       Test.make
        ~name:
          "no app.json earns rights without a card unless its program is the same bytes as a shipped one: an author of \
           teaide or the owner, a shipped name or title, a changed byte or a rights card left open or denied all stay withheld"
        ~count:(Pbt.count 1000)
        ~print:(fun (json, elm, provenance, installed, answer) ->
          Printf.sprintf "%S + %S, %s, installed %s, %s" json elm
            (match provenance with `Copy -> "a project's copy" | `Made -> "made" | `Foreign -> "foreign" | `Serving -> "serving" | `Unknown -> "unknown")
            (match installed with `Not -> "no" | `Other -> "with other rights")
            (match answer with Widgets.Rights.Unasked -> "unasked" | Unanswered -> "unanswered" | Allowed -> "allowed" | Denied -> "denied"))
        Gen.(
          let json =
            oneof
              [
                pure shipped_json;
                map (fun extra -> shipped_json ^ extra) (oneof_list [ " "; "\n"; "\t" ]);
                map
                  (fun ((author, name), (title, network)) ->
                    Printf.sprintf
                      {|{ "name": "%s", "title": "%s", "version": "0.1.0", "author": "%s", "kinds": [ "view" ], "rights": { "modules": {}, "calls": [], "files": "none", "commands": "none", "network": "%s", "devices": "reach", "account": "sign-in" }, "entries": [ "Devices" ] }|}
                      name title author network)
                  (pair
                     (pair (oneof_list [ "teaide"; "TeaIDE"; "gleb"; "Gleb"; "someone" ]) (oneof_list [ "devices"; "people"; "store" ]))
                     (pair (oneof_list [ "Your devices"; "People"; "Devices" ]) (oneof_list [ "none"; "any" ])));
              ]
          in
          let elm = oneof [ pure shipped_elm; map (fun extra -> shipped_elm ^ extra) (oneof_list [ "-- mine\n"; " " ]) ] in
          map
            (fun ((json, elm), (provenance, installed, answer)) -> (json, elm, provenance, installed, answer))
            (pair (pair json elm)
               (triple
                  (oneof_list [ `Copy; `Made; `Foreign; `Serving; `Unknown ])
                  (oneof_list [ `Not; `Other ])
                  (oneof_list [ Widgets.Rights.Unasked; Unanswered; Denied ]))))
        (fun (json, elm, provenance, installed, answer) ->
          match Apps.App.parse json with
          | Error _ -> true
          | Ok app ->
              let rights = Apps.App.lines app in
              let program json elm = Widgets.Rights.program [ "app.json"; json; "Devices"; elm ] in
              let standing =
                Widgets.Rights.standing
                  (match provenance with
                  | `Copy -> Some (Widgets.Rights.copy (Some (program json elm)) ~shipped:[ program shipped_json shipped_elm ])
                  | `Made -> Some Consent.Made
                  | `Foreign -> Some Consent.Foreign
                  | `Serving -> Some (Consent.Serving "devices")
                  | `Unknown -> None)
                  ~installed:(match installed with `Not -> None | `Other -> Some (rights @ [ "and more" ]))
                  ~rights answer
              in
              (match (standing, provenance, String.equal json shipped_json && String.equal elm shipped_elm) with
              | Widgets.Manifest.Granted, `Copy, true | Withheld, `Copy, false | Withheld, (`Made | `Foreign | `Serving | `Unknown), _ -> true
              | Granted, _, _ -> Test.fail_report "rights held without a card for a program that is not the shipped bytes"
              | Withheld, `Copy, true -> Test.fail_report "the shipped bytes were withheld")
              && Widgets.Rights.standing (Some Consent.Foreign) ~installed:None ~rights Allowed = Granted));
    ]
