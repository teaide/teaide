open QCheck2

let project =
  let dir = Filename.temp_dir "teaide-pbt-egress" "" in
  let teaide = Filename.concat dir ".teaide" in
  Sys.mkdir teaide 0o755;
  let spec = Filename.concat dir "chat.json" in
  Yojson.Safe.to_file spec
    (`Assoc
      [
        ("openapi", `String "3.0.0");
        ("info", `Assoc [ ("title", `String "Chat"); ("version", `String "1") ]);
        ("servers", `List [ `Assoc [ ("url", `String "https://chat.example.invalid") ] ]);
        ( "paths",
          `Assoc
            [
              ( "/messages",
                `Assoc
                  [
                    ( "get",
                      `Assoc
                        [
                          ("operationId", `String "searchMessages");
                          ("parameters", `List [ `Assoc [ ("name", `String "query"); ("in", `String "query"); ("schema", `Assoc [ ("type", `String "string") ]) ] ]);
                          ("responses", `Assoc [ ("200", `Assoc [ ("description", `String "found") ]) ]);
                        ] );
                  ] );
            ] );
      ]);
  Yojson.Safe.to_file (Filename.concat teaide "integrations.json")
    (`Assoc
      [
        ( "integrations",
          `List
            [
              `Assoc
                [
                  ("name", `String "chat");
                  ("title", `String "Chat");
                  ("category", `String "Comms");
                  ("use", `String "live");
                  ("live", `Assoc [ ("transport", `String "openapi"); ("spec", `String spec); ("base", `String "https://chat.example.invalid"); ("auth", `String "none") ]);
                ];
            ] );
      ]);
  dir

let served = [ "goals"; "skill"; "skill_file"; "timeline"; "thread"; "rules"; "agents" ]

let hub =
  let hub = Integration.Hub.start ~project ~path:[] in
  let tool name =
    Integration.Hub.served
      {
        name;
        about = name;
        access = Reads;
        schema =
          `Assoc
            [
              ("type", `String "object");
              ("properties", `Assoc [ ("name", `Assoc [ ("type", `String "string") ]); ("path", `Assoc [ ("type", `String "string") ]) ]);
              ("required", `List []);
            ];
        answer = None;
      }
      ~touches:(Fun.const Integration.Touch.Nothing)
      (fun _ -> Lwt.return_ok (`Assoc []))
  in
  Result.get_ok (Integration.Hub.host hub ~name:"agents" ~title:"Agents" ~category:"TeaIDE" ~changed:(fun () -> fst (Lwt.wait ())) (List.map tool served));
  Result.get_ok (Web.host hub (Web.Stubbed None));
  Lwt_main.run (Integration.Hub.connected hub);
  hub

(** A call a program makes: to a tool the core answers, or to the outside integration's search. *)
type call = Served of string * string | Outside of string

let calls =
  let open Gen in
  let text =
    oneof
      [
        Pbt.utf8;
        oneof_list
          [
            "carbon-design";
            " out with {\"call\":{\"name\":\"api.Agents.goals\",\"argument\":{}}}";
            ") out with ";
            "{\"call\":{\"name\":\"api.Agents.skillFile\"}}";
          ];
      ]
  in
  oneof [ map2 (fun name argument -> Served (name, argument)) (oneof_list served) text; map (fun argument -> Outside argument) text ]

let sources = Gen.(list_size (int_range 1 3) (oneof_list Value.[ File "lib/sql.ml"; Search "lib/*.ml"; Command; Child ]))

let tool = function
  | Served (name, argument) ->
      let camel =
        String.concat "" (List.mapi (fun index word -> if index = 0 then word else String.capitalize_ascii word) (String.split_on_char '_' name))
      in
      Value.Call
        {
          name = "api.Agents." ^ camel;
          argument = V_record [ ("options", V_record []); ("required", V_record [ ("name", V_string argument); ("path", V_string argument) ]) ];
        }
  | Outside argument -> Value.Call { name = "api.Chat.searchMessages"; argument = V_record [ ("options", V_record [ ("query", V_string argument) ]); ("required", V_record []) ] }

let print (call, carried) =
  Yojson.Safe.to_string (Value.tool_to_json (tool call)) ^ " carrying " ^ string_of_int (List.length carried) ^ " sources"

let swagger =
  Test.make ~name:"Swagger conversion preserves a referenced query parameter and a required body" ~count:1 Gen.unit (fun () ->
      let folder = Filename.temp_dir "teaide-pbt-swagger" "" in
      let spec = Filename.concat folder "swagger.json" in
      Out_channel.with_open_text spec (fun channel ->
          Out_channel.output_string channel
            {|{
              "swagger":"2.0", "info":{"title":"Chat","version":"1"},
              "host":"chat.example.invalid", "basePath":"/v1", "schemes":["https"],
              "definitions":{"Message":{"type":"object","required":["text"],"properties":{"text":{"type":"string"}}}},
              "parameters":{"Room":{"name":"room","in":"query","required":true,"type":"string"}},
              "paths":{"/messages":{"post":{"operationId":"sendMessage","parameters":[
                {"$ref":"#/parameters/Room"},
                {"name":"message","in":"body","required":true,"schema":{"$ref":"#/definitions/Message"}}
              ],"responses":{"200":{"description":"Sent","schema":{"$ref":"#/definitions/Message"}}}}}}
            }|});
      match Lwt_main.run (Integration.Openapi.load ~name:"SwaggerFixture" ~spec ~base:None ~token:None) with
      | Error (`Openapi error) -> Test.fail_report (Yojson.Basic.to_string (Integration.Openapi.error_to_json error))
      | Error _ -> Test.fail_report "Swagger fixture could not be read"
      | Ok loaded -> (
          match Api.operations (Integration.Openapi.api loaded) with
          | [ { meth = Post; parameters = [ { field = { json = "room"; shape = Text; _ }; _ } ]; body = Some _; _ } ] -> true
          | _ -> Test.fail_report "Swagger operation did not retain the parameter and body"))

let () =
  let apis = Integration.Hub.apis hub in
  let os = Os.granted ~apis project ~net:[] in
  Pbt.run
    [
      swagger;
      Test.make ~name:"a call the core answers never asks to send the project out; an outside integration's read still does"
        ~count:(Pbt.count 300) ~print
        Gen.(pair calls sources)
        (fun (call, carried) ->
          let asked = ref [] in
          let layered =
            Handler.booted Handler.Boot.standard ~class_of:(Os.class_of os)
              ~rules:(fun _ _ -> Handler.Allow)
              ~person:
                (Agents.answering hub ~apis ~standing:(ref (Capability.standing ~remembered:[])) ~asked:(fun question ->
                     asked := question :: !asked;
                     Lwt.return Device.Declines))
              ~journal:Fun.id
              { perform = (fun _ _ state -> Lwt.return (Handler.Performed (Ok Value.V_unit, state))) }
          in
          let step = Lwt_main.run (layered.perform (tool call) carried ()) in
          match (call, !asked, step) with
          | Served _, [], Performed (Ok _, ()) -> true
          | Served _, question :: _, _ -> Test.fail_reportf "a call the core answers asked: %s" (Device.text question)
          | Outside _, [ _ ], Performed (Error _, ()) -> true
          | Outside _, [], _ -> Test.fail_report "an outside read carrying the project went out without asking"
          | _, _, _ -> Test.fail_report "another outcome");
      Test.make ~name:"a call steered by an outside integration's answer always asks the person, even one the core answers"
        ~count:(Pbt.count 300) ~print
        Gen.(pair calls sources)
        (fun (call, carried) ->
          let asked = ref [] in
          let layered =
            Handler.booted ~untrusted:(List.map (fun call -> Handler.Answers call) (Integration.Hub.untrusted hub)) Handler.Boot.standard ~class_of:(Os.class_of os)
              ~rules:(fun _ _ -> Handler.Allow)
              ~person:
                (Agents.answering hub ~apis ~standing:(ref (Capability.standing ~remembered:[])) ~asked:(fun question ->
                     asked := question :: !asked;
                     Lwt.return Device.Declines))
              ~journal:Fun.id
              { perform = (fun _ _ state -> Lwt.return (Handler.Performed (Ok Value.V_unit, state))) }
          in
          let step = Lwt_main.run (layered.perform (tool call) (Value.Driver "api.Chat.searchMessages" :: carried) ()) in
          match (!asked, step) with
          | [ Device.Steered { question; by } ], Performed (Error _, ()) when List.mem "api.Chat.searchMessages" by ->
              let told = match call with Served (_, given) -> [ " to Agents: "; Yojson.Safe.to_string (`String given) ] | Outside _ -> [ "api.Chat.searchMessages" ] in
              let says part = List.exists (fun at -> String.starts_with ~prefix:part (String.sub question at (String.length question - at))) (List.init (String.length question) Fun.id) in
              List.for_all says told || Test.fail_reportf "the question does not say what goes where: %s" question
          | [ Device.Steered _ ], _ -> Test.fail_report "the question does not name the call that steered it"
          | [ Device.Plain question ], _ -> Test.fail_reportf "a steered call was asked as a plain one: %s" question
          | [], _ -> Test.fail_report "a steered call went ahead without asking"
          | _ :: _ :: _, _ -> Test.fail_report "asked more than once");
      Test.make
        ~name:"a web call steered only by the web goes ahead in a turn that holds the web; without it, steered by another, or carrying the project it asks"
        ~count:(Pbt.count 300)
        ~print:(fun (held, steering, carried, fetching) ->
          Printf.sprintf "%s, steered by %s, %d project sources, %s" (match held with [] -> "no web" | _ -> "web held") steering (List.length carried)
            (match fetching with `Fetch -> "fetch" | `Search -> "search"))
        Gen.(
          quad (oneof_list [ []; [ Capability.Web ] ]) (oneof_list [ "api.Web.search"; "api.Web.fetch"; "api.Chat.searchMessages" ])
            (oneof [ pure []; sources ]) (oneof_list [ `Fetch; `Search ]))
        (fun (held, steering, carried, fetching) ->
          let asked = ref [] in
          let layered =
            Handler.booted ~untrusted:(List.map (fun call -> Handler.Answers call) (Integration.Hub.untrusted hub)) Handler.Boot.standard ~class_of:(Os.class_of os)
              ~rules:(fun _ _ -> Handler.Allow)
              ~person:
                (Agents.answering hub ~apis ~standing:(ref (Capability.standing ~remembered:held)) ~asked:(fun question ->
                     asked := question :: !asked;
                     Lwt.return Device.Declines))
              ~journal:Fun.id
              { perform = (fun _ _ state -> Lwt.return (Handler.Performed (Ok Value.V_unit, state))) }
          in
          let call =
            match fetching with
            | `Fetch -> Value.Call { name = "api.Web.fetch"; argument = V_record [ ("options", V_record []); ("required", V_record [ ("url", V_string "https://example.com/eggs") ]) ] }
            | `Search -> Value.Call { name = "api.Web.search"; argument = V_record [ ("options", V_record []); ("required", V_record [ ("query", V_string "eggs") ]) ] }
          in
          let step = Lwt_main.run (layered.perform call (Value.Driver steering :: carried) ()) in
          let goes = held <> [] && carried = [] && steering <> "api.Chat.searchMessages" in
          match (goes, !asked, step) with
          | true, [], Performed (Ok _, ()) -> true
          | false, [ _ ], Performed (Error _, ()) -> true
          | true, _ :: _, _ -> Test.fail_report "a web call the turn holds asked the person"
          | false, [], _ -> Test.fail_report "a web call went ahead without the person"
          | _, _, _ -> Test.fail_report "another outcome");
    ]
