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
      Agent_spawned { agent = Protocol.Agent_id "plan"; goal; parent = None; task = "Planner" };
      Agent_step { agent = Protocol.Agent_id "plan"; step = 1; description = "reads report.ml" };
      Budget_tick { agent = Protocol.Agent_id "plan"; input_tokens = 900; output_tokens = 120 };
      Agent_spawned { agent = Protocol.Agent_id "code"; goal; parent = Some (Protocol.Agent_id "plan"); task = "Export code" };
      Agent_spawned { agent = Protocol.Agent_id "test"; goal; parent = Some (Protocol.Agent_id "plan"); task = "Tests" };
      Agent_finished { agent = Protocol.Agent_id "plan"; summary = "two subtasks" };
      Agent_step { agent = Protocol.Agent_id "code"; step = 1; description = "writes Csv.encode" };
      Agent_step { agent = Protocol.Agent_id "test"; step = 1; description = "writes test_csv.ml" };
      Budget_tick { agent = Protocol.Agent_id "code"; input_tokens = 2400; output_tokens = 800 };
      Agent_step { agent = Protocol.Agent_id "code"; step = 2; description = "edits report.ml" };
      Agent_failed { agent = Protocol.Agent_id "test"; reason = "dune test: 2 failed" };
      Agent_finished { agent = Protocol.Agent_id "code"; summary = "export done" };
    ]
  in
  match Log.open_ ~dir:project with
  | Error _ -> failwith "cannot open the log"
  | Ok log ->
      Lwt_main.run
        (Lwt.bind
           (Server.start ~root ~log { handle = (fun ~reply:_ _ -> Lwt.return_unit); watch = (fun ~sources:_ ~reply:_ -> Lwt.return_unit); display = Display.create ();
              layouts = Layout.Store.open_ log ~session ~owner:(Person_id "owner") ~dir:project;
              layers = Filename.concat project ".teaide-layers";
              settle = (fun proposal _ -> Error (Proposal_not_found { proposal }));
            })
           (fun started ->
             Printf.printf "%s\n%!" started.url;
             Lwt.bind (Lwt_unix.sleep (Float.max 1.0 (pace *. 4.))) (fun () ->
                 Lwt.bind
                   (Lwt_list.iter_s
                      (fun body ->
                        ignore (Log.append log ~session body);
                        Lwt_unix.sleep pace)
                      script)
                   (fun () ->
                     print_endline "script done";
                     started.stopped))))
