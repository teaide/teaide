let mcp = Filename.concat (Sys.getcwd ()) "../../../integrations/teaide_mcp.exe"

let () =
  Unix.putenv "TEAIDE_KEYCHAIN" "memory";
  Unix.putenv "TEAIDE_CONFIG" (Filename.temp_dir "teaide-waiting-config-" "")

let () =
  let project = Filename.temp_dir "teaide-waiting-" "" in
  let stdio name ~use command args =
    `Assoc
      [
        ("name", `String name);
        ("title", `String (String.capitalize_ascii name));
        ("category", `String "Test");
        ("use", `String use);
        ("demo", `Assoc [ ("transport", `String "stdio"); ("command", `String command); ("args", `List (List.map (fun arg -> `String arg) args)); ("env", `Assoc []) ]);
        ("needs", `List []);
      ]
  in
  Sys.mkdir (Filename.concat project ".teaide") 0o755;
  Yojson.Safe.to_file
    (List.fold_left Filename.concat project [ ".teaide"; "integrations.json" ])
    (`Assoc
      [
        ( "integrations",
          `List [ stdio "slow" ~use:"demo" "/bin/sh"
                [ "-c"; "if [ -e \"$1\" ]; then exec \"$0\" workspace; else touch \"$1\"; exit 3; fi"; mcp; Filename.concat project "started-once" ]; stdio "dormant" ~use:"off" mcp [ "workspace" ] ] );
      ]);
  Result.iter_error (fun _ -> failwith "the folder is not trusted") (Trust.grant ~project);
  Sys.mkdir (Filename.concat project "widgets") 0o755;
  let widget name imported =
    Out_channel.with_open_bin
      (List.fold_left Filename.concat project [ "widgets"; name ^ ".elm" ])
      (fun channel ->
        output_string channel
          (String.concat "\n"
             [
               "module " ^ name ^ " exposing (main)";
               "";
               "import Live";
               "import " ^ imported;
               "import Widget exposing (Widget)";
               "";
               "";
               "main =";
               "    Live.program { init = ( 0, Cmd.none ), update = \\_ count -> ( count, Cmd.none ), view = view, subscriptions = \\_ -> Sub.none }";
               "";
               "";
               "view : Int -> Widget ()";
               "view count =";
               "    Widget.text (\"count: \" ++ String.fromInt count)";
               "";
             ]))
  in
  widget "Waiter" "Slow";
  widget "Sleeper" "Dormant";
  let log = Result.get_ok (Log.open_ ~dir:project) in
  let hub = Integration.Hub.start ~project ~path:[] in
  let host =
    Widgets.Host.create log ~hub
      ~core:(Servers.Core.started ~widest:(fun mounts -> Servers.Mounts.granted mounts ~project ~apis:[] ~untrusted:[]))
      ~project ~session:(Protocol.Session_id "s1") ~packs:[] ~display:(Display.create ())
      ~workspace:{ starters = []; config = Filename.concat project ".teaide"; compiled = List.fold_left Filename.concat project [ ".teaide"; "compiled" ]; mode = Full_stack; viewers = (fun () -> []); members = (fun () -> []); invites = (fun () -> []); secrets = (fun _ -> []); paired = (fun () -> []); asks = (fun () -> []); account = (fun () -> No_cloud); enrolled = (fun () -> []); company = (fun () -> None); owner = (fun () -> "Owner"); agents = (fun _ -> []); reach = (fun () -> (Protocol.Local, "")); wifi = (fun () -> Wifi_unavailable "") }
  in
  Lwt.async (fun () -> Widgets.Host.run host);
  let story name =
    List.filter_map
      (fun (event : Protocol.event) ->
        match event.body with
        | Widget_waiting { widget = Widget_id known; integration } when known = name -> Some ("waiting " ^ integration)
        | Widget_failed { widget = Widget_id known; failure } when known = name -> Some ("failed " ^ Widgets.Host.failure_code failure)
        | Widget_installed { widget = Widget_id known; _ } when known = name -> Some "installed"
        | Widget_live { widget = Widget_id known; _ } when known = name -> Some "live"
        | _ -> None)
      (Log.since log 0)
  in
  let rec settled deadline =
    if (List.mem "live" (story "Waiter") && story "Sleeper" <> []) || Unix.gettimeofday () > deadline then Lwt.return_unit
    else Lwt.bind (Lwt_unix.sleep 0.2) (fun () -> settled deadline)
  in
  Lwt_main.run (settled (Unix.gettimeofday () +. 30.));
  match
    List.filter_map Fun.id
      [
        (match story "Waiter" with
        | "waiting Slow" :: rest when List.mem "live" rest && not (List.exists (String.starts_with ~prefix:"failed") rest) -> None
        | told -> Some ("a widget whose integration was still connecting: " ^ String.concat ", " told));
        (match story "Sleeper" with
        | [ "failed integration_off Dormant" ] -> None
        | told -> Some ("a widget whose integration is off: " ^ String.concat ", " told));
      ]
  with
  | [] -> print_endline "a widget waits quietly for its integration, builds once it connects, and fails plainly when it is off"
  | failures ->
      List.iter prerr_endline failures;
      exit 1
