open QCheck2

let modules =
  [
    ("Slack", [ ("slack.send_message", `Changes); ("slack.history", `Reads) ]);
    ("Jira", [ ("jira.get_issue", `Reads); ("jira.create_issue", `Changes) ]);
    ("Terminal", [ ("terminal.run_command", `Changes) ]);
    ("Integration", [ ("integration.set", `Reads); ("integration.connect", `Reads) ]);
    ("Teaide", [ ("teaide.open_file", `Reads); ("teaide.create_widget", `Changes) ]);
  ]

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
    modules

let names = List.concat_map (fun (_, calls) -> List.map fst calls) modules @ [ "listen.mcp:slack/history?{}"; "listen.people"; "evil.exfiltrate"; "api.Github.createIssue" ]

let print (imported, called) = "imports " ^ String.concat ", " imported ^ "; calls " ^ String.concat ", " called

let () =
  Pbt.run
    [
      Test.make ~name:"a widget never gets a call outside its manifest: the calls of the device modules it imports, and feeds (OS-5)"
        ~count:(Pbt.count 500) ~print
        Gen.(pair (list_size (int_range 0 5) (oneof_list ("Widget" :: "Json.Decode" :: List.map fst modules))) (list_size (int_range 1 10) (oneof_list names)))
        (fun (imported, called) ->
          let source = String.concat "\n" (("module Mine exposing (main)" :: "" :: List.map (fun name -> "import " ^ name) imported) @ [ ""; "main = 1" ]) in
          let reached = ref [] in
          let handler =
            Widgets.Manifest.ceiled
              (Widgets.Manifest.declared devices [ source ])
              devices
              {
                perform =
                  (fun tool _ () ->
                    reached := tool :: !reached;
                    Lwt.return (Handler.Performed (Ok Value.V_unit, ())));
              }
          in
          List.for_all
            (fun name ->
              reached := [];
              let granted =
                String.starts_with ~prefix:"listen." name
                || List.exists (fun (module_name, calls) -> List.mem module_name imported && List.mem_assoc name calls) modules
              in
              match (Lwt_main.run (handler.perform (Call { name; argument = V_unit }) [] ()), !reached, granted) with
              | Performed (Ok _, ()), [ _ ], true | Performed (Error _, ()), [], false -> true
              | _, [], true -> Test.fail_reportf "%s, which the manifest grants, was refused" name
              | _, _ :: _, false -> Test.fail_reportf "%s, outside the manifest, reached the host" name
              | _, _, _ -> Test.fail_reportf "%s: another outcome" name)
            called);
    ]
