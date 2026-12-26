let () =
  let project, root, pace =
    match Sys.argv with
    | [| _; project; root |] -> (project, root, 0.25)
    | [| _; project; root; pace |] -> (project, root, float_of_string pace)
    | _ -> failwith "usage: live PROJECT SHELL_ROOT [SECONDS_PER_EVENT]"
  in
  let session = Protocol.Session_id "s_live" in
  let goal = Protocol.Goal_id "g1" in
  let script =
    [
      Protocol.Goal_created { goal; text = "Add CSV export of the report" };
      Agent_spawned { agent = Protocol.Agent_id "plan"; goal; parent = None; task = "Planner"; title = None; role = None };
      Agent_step { agent = Protocol.Agent_id "plan"; step = 1; description = "reads report.ml" };
      Budget_tick { agent = Protocol.Agent_id "plan"; input_tokens = 900; output_tokens = 120; counted = None; cached_tokens = None; written_tokens = None; model = None; step = None; over = None };
      Agent_spawned { agent = Protocol.Agent_id "code"; goal; parent = Some (Protocol.Agent_id "plan"); task = "Export code"; title = None; role = None };
      Agent_spawned { agent = Protocol.Agent_id "test"; goal; parent = Some (Protocol.Agent_id "plan"); task = "Tests"; title = None; role = None };
      Agent_finished { agent = Protocol.Agent_id "plan"; summary = "two subtasks" };
      Agent_step { agent = Protocol.Agent_id "code"; step = 1; description = "writes Csv.encode" };
      Agent_step { agent = Protocol.Agent_id "test"; step = 1; description = "writes test_csv.ml" };
      Budget_tick { agent = Protocol.Agent_id "code"; input_tokens = 2400; output_tokens = 800; counted = None; cached_tokens = None; written_tokens = None; model = None; step = None; over = None };
      Agent_step { agent = Protocol.Agent_id "code"; step = 2; description = "edits report.ml" };
      Agent_failed { agent = Protocol.Agent_id "test"; reason = "dune test: 2 failed"; report = None };
      Agent_finished { agent = Protocol.Agent_id "code"; summary = "export done" };
    ]
  in
  match Log.open_ ~dir:project with
  | Error _ -> failwith "cannot open the log"
  | Ok log ->
      let display = Display.create () in
      let host =
        Option.map
          (fun folder ->
            let hub = Integration.Hub.start ~project ~path:(Integration.Hub.near Sys.executable_name) in
            ignore (Node.Served.host hub ~project ~room:Node.Served.Project);
            Widgets.Host.create log ~hub
              ~core:(Servers.Core.started ~widest:(fun mounts -> Servers.Mounts.granted mounts ~project ~apis:[] ~untrusted:[]))
              ~project ~session ~packs:[ folder ] ~display
              ~workspace:{ starters = [ "home" ]; config = Filename.concat project ".teaide"; compiled = List.fold_left Filename.concat project [ ".teaide"; "compiled" ]; mode = Full_stack; viewers = (fun () -> []); members = (fun () -> []); invites = (fun () -> []); secrets = (fun _ -> []); paired = (fun () -> []); asks = (fun () -> []); account = (fun () -> No_cloud); enrolled = (fun () -> []); company = (fun () -> None); owner = (fun () -> "Owner"); agents = (fun _ -> []); reach = (fun () -> (Protocol.Local, "")); wifi = (fun () -> Wifi_unavailable "") })
          (Sys.getenv_opt "TEAIDE_LIVE_PACKS")
      in
      Lwt_main.run
        (let open Lwt.Syntax in
         let* started =
           Listener.start ~root ~kept:(List.fold_left Filename.concat project [ ".teaide"; "gzipped" ]) ~log
              {
                relay = Relay.opened ~reach:(fun _ -> Lwt.return_ok Projects.Core.Here) ~ready:(fun _ -> Lwt.return_unit) ~connect:Relay.wire;
                handle = (fun ~by:_ ~runs:_ ~reply:_ _ -> Lwt.return_unit);
                owned = (fun ~call:_ ~integration:_ ~tool:_ ~arguments:_ ~reply:_ -> Lwt.return_unit);
                watch = Option.fold ~none:(fun ~sources:_ ~reply:_ -> Lwt.return_unit) ~some:Widgets.Host.watch host;
                display;
                reaches = (fun _ -> Display.Sent);
                layouts = Layout.Store.open_ log ~session ~owner:(Person_id "owner") ~dir:project;
                team =
                  {
                    door =
                      Team.Door.create log ~session ~project ~org:(List.fold_left Filename.concat project [ ".teaide"; "team" ])
                        ~owner:{ handle = Team.Handle.of_name "owner"; name = "owner"; email = ""; team = ""; title = ""; layer = None; github = None };
                    judge = (fun _ _ -> Lwt.return_error (Protocol.Wrong_channel { kind = "ruling" }));
                    github = (fun _ ~token:_ -> Lwt.return_error Protocol.Github_token_empty);
                    layers = (fun _ -> Filename.concat project ".teaide-layers");
                    surface = (fun _ name -> name);
                    web = (fun ~origin:_ _ -> Lwt.return_none);
                    veil = Team.Veil.create ~folder:project;
                  };
                standing = (fun () -> Trust.Trusted);
                folder = project;
                host = (fun () -> "Owner");
                trusted = (fun () -> Lwt.return_ok ());
                mcp = { tools = (fun () -> Integration.Surface.of_integrations []); placed = (fun _ -> None); asked = (fun ~said:_ _ -> Lwt.return Listener.Declined); resources = [] };
                pages = [];
                secret = (fun ~integration ~variable _ -> Lwt.return_error (Protocol.Secret_refused { integration; variable; report = "no integrations here" }));
                use = (fun ~integration _ -> Lwt.return_error (Protocol.Integration_unchanged { integration; report = "no integrations here" }));
              }
         in
         Printf.printf "%s\n%!" started.url;
         Option.iter (fun host -> Lwt.async (fun () -> Widgets.Host.run host)) host;
         let* () =
           Option.fold
             ~none:(Lwt_unix.sleep (Float.max 1.0 (pace *. 4.)))
             ~some:(fun _ -> Lwt.map ignore (Lwt_io.read_line_opt Lwt_io.stdin))
             host
         in
         let* () =
           Lwt_list.iter_s
             (fun body ->
               ignore (Log.append log ~session body);
               Lwt_unix.sleep pace)
             script
         in
         print_endline "script done";
         started.stopped)
