let () =
  match Node.Cli.parse (List.tl (Array.to_list Sys.argv)) with
  | Error failure ->
      prerr_endline Node.Cli.usage;
      prerr_endline
        ("teaide: "
        ^ Yojson.Safe.to_string (match failure with `Cli error -> Node.Cli.json_of_error error | `Target error -> Node.Target.json_of_error error));
      exit (Verbs.code Usage)
  | Ok (Core { project; shell }) -> (
      let project = Option.value project ~default:(Sys.getcwd ()) in
      let root =
        Option.value shell
          ~default:
            (Option.value (Node.Bundle.shell ~executable:Sys.executable_name)
               ~default:
                 (List.fold_left Filename.concat (Filename.dirname Sys.executable_name)
                    [ Filename.parent_dir_name; Filename.parent_dir_name; "shell"; "www" ]))
      in
      (match Telemetry.start ~project ~service:Telemetry.Core with
      | Ok () | Error (`Telemetry Telemetry.Started) -> ()
      | Error (`Telemetry (Telemetry.Unwritable { path; problem })) ->
          Printf.eprintf "teaide: telemetry is off, %s: %s\n%!" path (Unix.error_message problem));
      match Log.open_ ~dir:project with
      | Error (`Log (Log.Unreadable report)) ->
          prerr_endline ("teaide: cannot open the log: " ^ report);
          exit 1
      | Error (`Log (Log.Corrupt { line; damage })) ->
          Printf.eprintf "teaide: log line %d is corrupt: %s\n" line
            (match damage with
            | Log.Not_json report -> "not JSON: " ^ report
            | Log.Out_of_order seq -> Printf.sprintf "seq %d is out of order" seq
            | Log.Not_event (Unknown_kind { kind }) -> "unknown event kind " ^ kind
            | Log.Not_event (Mismatch { expected; got }) -> Printf.sprintf "expected %s, got %s" expected got
            | Log.Not_event (Unknown_tag { variant; given }) -> Printf.sprintf "unknown %s tag %s" variant given);
          exit 1
      | Ok log ->
          Sys.set_signal Sys.sigpipe Sys.Signal_ignore;
          let root_dir = project in
          let session = Protocol.Session_id (Printf.sprintf "s_%x" (int_of_float (Unix.time ()))) in
          let toolchain =
            match Toolchain.adopt project with
            | Toolchain.Adopted found -> found
            | Toolchain.Fallen_back { inherited; error } ->
                prerr_endline ("teaide: the project's toolchain is not used: " ^ Yojson.Safe.to_string (Toolchain.json_of_error error));
                inherited
          in
          let kernel = Kernel.create log (Workspace.at project) ~toolchain ~session in
          let hub = Integration.Hub.start ~project:root_dir ~path:(Integration.Hub.near Sys.executable_name) in
          let host = Widgets.Host.create log ~hub ~project:root_dir ~session in
          let agents = Agents.create log ~session ~project:root_dir ~hub in
          let converse =
            match Converse.create log ~project:root_dir ~agents ~hub with
            | Ok converse -> converse
            | Error (`Store (Chat.Store.Unreadable { path; report } | Unwritable { path; report }) | `Home (Chat.Home.Unreadable { path; report } | Unwritable { path; report })) ->
                Printf.eprintf "teaide: cannot open the conversations, %s: %s\n" path report;
                exit 1
          in
          let author (person : Collab.Person.t) =
            Converse.person converse person.id ~name:(Collab.Person.Name.to_string person.name) ~colour:(Collab.Colour.to_string person.colour)
          in
          let collab =
            Collab.Relay.create ~log ~session ~dir:root_dir
              ~conversations:
                { command = (fun person command -> Converse.command converse ~author:(author person) command); recorded = Converse.recorded converse }
              {
                owner =
                  Option.value
                    (List.find_map
                       (fun variable ->
                         Option.bind (Sys.getenv_opt variable) (fun text ->
                             Result.to_option (Collab.Person.Name.of_string text)))
                       [ "TEAIDE_NAME"; "USER"; "LOGNAME" ])
                    ~default:(Result.get_ok (Collab.Person.Name.of_string "owner"));
                remote =
                  Option.map
                    (fun text ->
                      match Collab.Origin.parse text with
                      | Ok remote -> remote
                      | Error (`Origin _) ->
                          prerr_endline ("teaide: TEAIDE_ORIGIN must be a bare https:// origin, not " ^ text);
                          exit 1)
                    (Sys.getenv_opt "TEAIDE_ORIGIN");
              }
          in
          let owner = author (Collab.Relay.owner collab) in
          Result.iter_error
            (fun problem -> prerr_endline ("teaide: the Ask questions were not migrated: " ^ Yojson.Safe.to_string (Protocol.problem_to_json problem)))
            (Converse.migrate converse ~asker:owner);
          Result.iter_error
            (fun (`Hub problem) ->
              prerr_endline ("teaide: the agents integration did not start: " ^ Yojson.Safe.to_string (Integration.Hub.json_of_error (`Hub problem))))
            (Roster.host log ~session ~project:root_dir agents converse ~owner hub);
          Result.iter_error
            (fun (`Hub problem) ->
              prerr_endline ("teaide: the node integration did not start: " ^ Yojson.Safe.to_string (Integration.Hub.json_of_error (`Hub problem))))
            (Node.Served.host hub ~project:root_dir);
          let elsewhere =
            {
              Kernel.widget_event = Widgets.Host.event host;
              tool_call =
                (fun ~call ~integration ~tool ~arguments ~reply ->
                  Lwt.bind (Integration.Hub.call hub ~integration ~tool arguments) (function
                    | Ok result -> reply (Protocol.Tool_answered { call; result })
                    | Error error -> reply (Protocol.Tool_refused { call; problem = Integration.Hub.problem ~integration ~tool error })));
              input_submit =
                (fun ~text ~reply ->
                  match Widgets.Blueprint.asked text with
                  | Some order -> Widgets.Host.make host order ~reply
                  | None -> (
                      match Maker.wish text with
                      | Some wish ->
                          Lwt.async (fun () -> Maker.ask log ~project:root_dir ~reply wish);
                          Lwt.return_unit
                      | None ->
                          reply
                            (Result.fold
                               ~ok:(fun goal -> Protocol.Info { info = Goal_started { goal } })
                               ~error:(fun problem -> Protocol.Problem { problem })
                               (Agents.start agents ~context:[] text))));
              widget_create =
                (fun ~name ~integration ~tool ~arguments ->
                  Widgets.Host.make host (Widgets.Blueprint.tool ~name ~integration ~tool arguments));
              widget_create_from_bus = (fun ~name ~source -> Widgets.Host.make host (Widgets.Blueprint.bus ~name ~source));
              auto_view = Widgets.Host.view host;
              goal_stop =
                (fun ~goal ~reply ->
                  Result.fold ~ok:Lwt.return ~error:(fun problem -> reply (Protocol.Problem { problem })) (Agents.stop_goal agents goal));
              agent_stop =
                (fun ~agent ~reply ->
                  Result.fold ~ok:Lwt.return ~error:(fun problem -> reply (Protocol.Problem { problem })) (Agents.stop_agent agents agent));
              editor_focused = Widgets.Host.focus host;
            }
          in
          Lwt_main.run
            (Lwt.bind
               (Server.start ~callback:(Integration.Hub.callback hub) ~root ~log ~collab ~pty:(Pty.route hub)
                  { handle = Kernel.handle kernel elsewhere; watch = Widgets.Host.watch host })
               (fun started ->
                 Printf.printf "TeaIDE: %s\nlog: %d events\n%!" started.url (Log.last log);
                 Integration.Hub.serving hub ~origin:started.origin;
                 Lwt.async (fun () -> Widgets.Host.run host);
                 Lwt.async (fun () -> Converse.watch converse ~owner);
                 started.stopped)))
  | Ok command -> exit (Verbs.code (Lwt_main.run (Verbs.run command)))
