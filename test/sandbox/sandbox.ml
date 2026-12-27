(** What a simulated agent does next. *)
type act =
  | Step of string
  | Stage of { claim : string; hunks : Protocol.hunk list }
  | Ask of { question : string; options : string list }
  | Fail of string
  | Finish of string

let hunks =
  [|
    {
      Protocol.file = "src/report.ml";
      before = "let export rows =\n  List.iter print_row rows\n\nlet print_row row =\n  print_endline (Row.to_string row)\n";
      after =
        "let export ~format rows =\n  match format with\n  | `Text -> List.iter print_row rows\n  | `Csv -> print_string (Csv.encode (List.map Row.cells rows))\n\nlet print_row row =\n  print_endline (Row.to_string row)\n";
    };
    {
      file = "src/csv.ml";
      before = "";
      after =
        "let quote cell =\n  if String.exists (fun c -> c = ',' || c = '\"') cell then\n    \"\\\"\" ^ String.concat \"\\\"\\\"\" (String.split_on_char '\"' cell) ^ \"\\\"\"\n  else cell\n\nlet encode rows =\n  String.concat \"\\n\" (List.map (fun row -> String.concat \",\" (List.map quote row)) rows)\n";
    };
    {
      file = "src/auth/session.ml";
      before =
        "let validate token =\n  match Store.find token with\n  | Some session -> Ok session\n  | None -> Error `Unknown\n";
      after =
        "let validate ~now token =\n  match Store.find token with\n  | Some session when Session.expires session > now -> Ok session\n  | Some _ -> Error `Expired\n  | None -> Error `Unknown\n";
    };
    {
      file = "test/test_csv.ml";
      before = "";
      after =
        "let () =\n  assert (Csv.encode [ [ \"a\"; \"b\" ] ] = \"a,b\");\n  assert (Csv.encode [ [ \"a,b\" ] ] = \"\\\"a,b\\\"\")\n";
    };
    {
      file = "src/http/router.ml";
      before = "let routes = [\n  get \"/report\" Report.show;\n]\n";
      after = "let routes = [\n  get \"/report\" Report.show;\n  get \"/report.csv\" (Report.export ~format:`Csv);\n]\n";
    };
  |]

let () =
  let project, root, drip =
    match Sys.argv with
    | [| _; project; root |] -> (project, root, None)
    | [| _; project; root; "--drip"; folder |] -> (project, root, Some folder)
    | _ -> failwith "usage: sandbox PROJECT SHELL_ROOT [--drip WIDGETS]"
  in
  Random.init 7;
  ignore (Telemetry.start ~project ~service:Telemetry.Core);
  Array.iter
    (fun (hunk : Protocol.hunk) ->
      let file = Filename.concat project hunk.file in
      if hunk.before <> "" && not (Sys.file_exists file) then (
        ignore (Sys.command (Filename.quote_command "mkdir" [ "-p"; Filename.dirname file ]));
        Out_channel.with_open_bin file (fun channel -> output_string channel hunk.before)))
    hunks;
  match Log.open_ ~dir:project with
  | Error _ -> failwith "cannot open the log"
  | Ok log ->
      let session = Protocol.Session_id "s_sandbox" in
      let append body = ignore (Log.append log ~session body) in
      let counter = ref (Log.last log) in
      let fresh prefix =
        incr counter;
        Printf.sprintf "%s%d" prefix !counter
      in
      let pause low high = Lwt_unix.sleep (low +. Random.float (high -. low)) in
      let rec awaited pick seq =
        Lwt.bind (Log.after log seq) (fun events ->
            Option.fold
              ~none:(awaited pick (seq + List.length events))
              ~some:Lwt.return
              (List.find_map (fun (event : Protocol.event) -> pick event.body) events))
      in
      let tick agent =
        append
          (Budget_tick { agent; input_tokens = 300 + Random.int 2500; output_tokens = 50 + Random.int 900; counted = None; cached_tokens = None; written_tokens = None; model = None; step = None; over = None })
      in
      let pick_hunks () =
        List.init (1 + Random.int 2) (fun _ -> hunks.(Random.int (Array.length hunks)))
      in
      let rec run agent acts =
        match acts with
        | [] -> Lwt.return_unit
        | Step description :: rest ->
            append (Agent_step { agent; step = 1 + Random.int 9; description });
            tick agent;
            Lwt.bind (pause 1.5 4.) (fun () -> run agent rest)
        | Stage { claim; hunks } :: rest ->
            let diff = Protocol.Diff_id (fresh "d") in
            let from = Log.last log in
            append (Diff_staged { diff; author = By_agent agent; claim; hunks; unshown = None });
            Lwt.bind
              (awaited
                 (function
                   | Protocol.Diff_accepted settled when settled.diff = diff -> Some `Accepted
                   | Protocol.Diff_returned settled when settled.diff = diff -> Some (`Returned settled.note)
                   | _ -> None)
                 from)
              (function
                | `Accepted -> run agent rest
                | `Returned note ->
                    run agent
                      (Step ("reworking: " ^ note)
                      :: Stage { claim = claim ^ " (after the note)"; hunks = pick_hunks () }
                      :: rest))
        | Ask { question; options } :: rest ->
            let decision = Protocol.Decision_id (fresh "q") in
            let from = Log.last log in
            append (Decision_asked { decision; agent; question; options; elsewhere = None; command = None });
            Lwt.bind
              (awaited
                 (function
                   | Protocol.Decision_answered answered when answered.decision = decision -> Some answered.choice
                   | _ -> None)
                 from)
              (fun choice -> run agent (Step ("got the answer: " ^ choice) :: rest))
        | Fail reason :: _ ->
            append (Agent_failed { agent; reason; report = None });
            Lwt.return_unit
        | Finish summary :: _ ->
            append (Agent_finished { agent; summary });
            Lwt.return_unit
      in
      let spawn goal parent task acts =
        let agent = Protocol.Agent_id (fresh "a") in
        append (Agent_spawned { agent; goal; parent; task; title = None; role = None });
        Lwt.bind (pause 0.5 1.5) (fun () -> run agent acts)
      in
      let worker task =
        let ending =
          match Random.int 5 with
          | 0 -> [ Step "runs dune test"; Fail "dune test: 2 failed" ]
          | 1 ->
              [
                Ask
                  {
                    question = "\"" ^ task ^ "\": change the public signature or add a new function next to it?";
                    options = [ "Change the signature"; "A new function next to it" ];
                  };
                Stage { claim = task; hunks = pick_hunks () };
                Finish "done";
              ]
          | _ -> [ Stage { claim = task; hunks = pick_hunks () }; Finish "done" ]
        in
        Step "reads the code" :: Step "writes the changes" :: ending
      in
      let goal goal text tasks =
        append (Goal_created { goal; text });
        Lwt.bind (pause 0.5 1.) (fun () ->
            let planner = Protocol.Agent_id (fresh "a") in
            append (Agent_spawned { agent = planner; goal; parent = None; task = "Planner"; title = None; role = None });
            Lwt.bind
              (run planner [ Step "reads the task"; Step "splits it into subtasks" ])
              (fun () ->
                Lwt.join
                  (List.map (fun task -> spawn goal (Some planner) task (worker task)) tasks
                  @ [
                      Lwt.map
                        (fun () ->
                          append
                            (Agent_finished
                               { agent = planner; summary = Printf.sprintf "%d subtasks" (List.length tasks) }))
                        (pause 0.2 0.5);
                    ])))
      in
      Result.iter_error (fun (`Trust (Trust.Unwritable { path; report })) -> Printf.eprintf "sandbox: the trust is not saved, %s: %s\n%!" path report) (Trust.preset ~project);
      let toolchain =
        match Toolchain.adopt project with
        | Toolchain.Adopted found -> found
        | Toolchain.Fallen_back { inherited; error } ->
            prerr_endline ("teaide: the project's toolchain is not used: " ^ Toolchain.said error);
            inherited
      in
      let kernel = Commands.create log (Workspace.at project) ~toolchain ~session in
      let hub = Integration.Hub.start ~project ~path:(Integration.Hub.near Sys.executable_name) in
      let display = Display.create () in
      let core = Servers.Core.started ~widest:(Agents.widest ~project hub) in
      let host =
        Widgets.Host.create log ~hub ~core ~project ~session
          ~packs:[ List.fold_left Filename.concat root [ Filename.parent_dir_name; Filename.parent_dir_name; "packs" ] ]
          ~display
          ~workspace:{ starters = [ "home" ]; config = Filename.concat project ".teaide"; compiled = List.fold_left Filename.concat project [ ".teaide"; "compiled" ]; mode = Full_stack; viewers = (fun () -> []); members = (fun () -> []); invites = (fun () -> []); secrets = (fun _ -> []); paired = (fun () -> []); asks = (fun () -> []); account = (fun () -> No_cloud); enrolled = (fun () -> []); company = (fun () -> None); owner = (fun () -> "Owner"); agents = (fun _ -> []); reach = (fun () -> (Protocol.Local, "")); wifi = (fun () -> Wifi_unavailable "") }
      in
      let skills =
        Skills.Catalog.roots ~config:(Filename.concat project ".teaide") ~project
          ~built_in:(List.fold_left Filename.concat root [ Filename.parent_dir_name; Filename.parent_dir_name; "skills" ])
      in
      let studio = Studio.create log ~session ~project ~core ~data:(List.fold_left Filename.concat skills.built_in [ "ui-ux-pro-max"; "data" ]) ~shell:(fst (Lwt.wait ())) in
      ignore (Studio.host studio hub);
      let agents = Agents.create ~widget_host:host log ~session ~project ~toolchain ~hub ~skills ~studio ~core ~sight:(Widgets.Host.sighted host ~patience:15.) ~outlines:(fun () -> Widgets.Host.outlines host) ~thoughts:(Widgets.Host.thoughts host) ~person:(Filename.concat project ".teaide-person") ~arranged:(fst (Lwt.wait ())) ~machines:(Machines.Registry.create log ~session ~project:"." ~socket:None (Servers.Core.mounts core)) in
      Result.iter
        (fun converse ->
          ignore
            (Roster.host log ~session ~project ~skills agents converse
               ~owner:(Converse.person converse (Person_id "p1") ~name:"Sandbox" ~colour:"purple")
               ~members:(fun () -> []) ~answers:(fun _ _ -> Ok Backing.Its_owner) hub))
        (Converse.create log ~session ~project
           ~machine:{ data = Filename.concat project ".teaide-machine"; config = Filename.concat project ".teaide-person"; general = Filename.concat project ".teaide-general"; registered = (fun () -> []) }
           ~agents ~hub);
      let layouts = Layout.Store.open_ log ~session ~owner:(Person_id "owner") ~dir:project in
      ignore (Layout.Store.host layouts ~owner:(Person_id "owner") hub);
      ignore (Node.Served.host hub ~project ~room:Node.Served.Project);
      let pulls = Inbox.Pulls.create log ~session hub in
      ignore (Inbox.Pulls.host pulls);
      let elsewhere =
        {
          Commands.widget_event = Widgets.Host.event host;
          widget_pointer = Widgets.Host.pointer host;
          tool_call =
            (fun ~call ~integration ~tool ~arguments ~reply ->
              Lwt.bind (Integration.Hub.call hub ~integration ~tool arguments) (function
                | Ok result -> reply (Protocol.Tool_answered { call; result })
                | Error error -> reply (Protocol.Tool_refused { call; problem = Integration.Hub.problem ~integration ~tool error })));
          browser = (fun ~by:_ _ ~reply:_ -> Lwt.return_unit);
          input_submit =
            (fun ~by:_ ~text ~reply ->
              match Widgets.Blueprint.asked text with
              | Some order -> Widgets.Host.make host order ~reply
              | None ->
                  let started = Protocol.Goal_id (fresh "g") in
                  Lwt.async (fun () -> goal started text [ "Analyse: " ^ text; "Implement: " ^ text; "Tests: " ^ text ]);
                  reply (Protocol.Info { info = Goal_started { goal = started } }));
          chat_say = (fun ~by:_ ~text:_ ~attachments:_ ~session:_ ~delivery:_ ~addressed:_ ~groom_with:_ ~reply -> reply (Protocol.Problem { problem = Wrong_channel { kind = "chat.say" } }));
          chat_start = (fun ~by:_ ~conversation:_ ~text:_ ~reply -> reply (Protocol.Problem { problem = Wrong_channel { kind = "chat.start" } }));
          groom_step = (fun ~by:_ ~conversation:_ ~groom:_ _ ~reply -> reply (Protocol.Problem { problem = Wrong_channel { kind = "groom.step" } }));
          chat_action = (fun ~action ~reply -> reply (Protocol.Problem { problem = Provider_action_unavailable { action } }));
          chat_new = (fun ~by:_ ~text:_ ~place:_ ~attachments:_ ~waiting:_ ~groom_with:_ ~reply -> reply (Protocol.Problem { problem = Wrong_channel { kind = "chat.new" } }));
          chat_place = (fun ~session:_ ~change:_ ~reply -> reply (Protocol.Problem { problem = Wrong_channel { kind = "chat.place" } }));
          chat_delete = (fun ~conversation:_ ~reply -> reply (Protocol.Problem { problem = Wrong_channel { kind = "conversation.set" } }));
          chat_edits = (fun ~session:_ ~choice:_ ~reply -> reply (Protocol.Problem { problem = Wrong_channel { kind = "chat.edits_choose" } }));
          review_remark = (fun ~session:_ ~remark:_ ~path:_ ~line:_ ~text:_ ~reply -> reply (Protocol.Problem { problem = Wrong_channel { kind = "review.remark" } }));
          review_drop = (fun ~session:_ ~remark:_ ~reply -> reply (Protocol.Problem { problem = Wrong_channel { kind = "review.drop" } }));
          review_send = (fun ~session:_ ~answer:_ ~words:_ ~reply -> reply (Protocol.Problem { problem = Wrong_channel { kind = "review.send" } }));
          worktree_retire = (fun ~path:_ ~work:_ ~reply -> reply (Protocol.Problem { problem = Wrong_channel { kind = "worktree.retire" } }));
          widget_create =
            (fun ~name ~integration ~tool ~arguments ->
              Widgets.Host.make host (Widgets.Blueprint.tool ~name ~integration ~tool arguments));
          widget_create_from_bus = (fun ~name ~source -> Widgets.Host.make host (Widgets.Blueprint.bus ~name ~source));
          auto_view = Widgets.Host.view host;
          goal_stop = (fun ~goal ~reply -> reply (Protocol.Problem { problem = Goal_not_running { goal } }));
          question_stop = (fun ~question ~keep:_ ~reply -> reply (Protocol.Problem { problem = Question_not_running { question } }));
          question_look = (fun ~question ~reply -> reply (Protocol.Question_looked { question; command = None }));
          question_skip = (fun ~question:_ ~command ~reply -> reply (Protocol.Problem { problem = Command_not_running { command } }));
          goal_continue = (fun ~goal ~budget:_ ~reply -> reply (Protocol.Problem { problem = Goal_not_found { goal } }));
          agent_stop = (fun ~agent ~reply -> reply (Protocol.Problem { problem = Agent_not_running { agent } }));
          agent_retry = (fun ~agent ~reply -> reply (Protocol.Problem { problem = Agent_not_running { agent } }));
          editor_focused = Widgets.Host.focus host;
          ref_focused = (fun ~ref:_ -> Lwt.return_unit);
          evidence_export = (fun ~scope:_ ~reply:_ -> Lwt.return_unit);
          widget_undo =
            (fun ~question ~widget ~reply ->
              Lwt.bind (Agents.undo_widget agents ~question ~widget) (function Ok () -> Lwt.return_unit | Error problem -> reply (Protocol.Problem { problem })));
          widget_drop =
            (fun ~widget ->
              Widgets.Host.drop host ~widget;
              Lwt.return_unit);
          widget_restore = (fun ~widget ~reply -> Widgets.Host.restore host ~widget ~reply);
          person_active = (fun () -> Widgets.Host.active host);
          chat_present = (fun ~session -> Widgets.Host.entered host ~session);
          chat_open = (fun ~widget ~subject -> Widgets.Host.handed host ~widget ~subject);
          room_rule = (fun ~by:_ ~conversation:_ _ ~reply:_ -> Lwt.return_unit);
          room_pause = (fun ~by:_ ~conversation:_ ~agent:_ _ ~reply:_ -> Lwt.return_unit);
          room_remove = (fun ~by:_ ~conversation:_ ~agent:_ ~reply:_ -> Lwt.return_unit);
          room_bring = (fun ~by:_ ~conversation:_ _ _ ~reply:_ -> Lwt.return_unit);
          room_owner_answer = (fun ~by:_ ~conversation:_ ~agent:_ ~ask:_ _ ~reply:_ -> Lwt.return_unit);
          room_offers = (fun ~by:_ ~conversation:_ ~reply:_ -> Lwt.return_unit);
          queue = (fun ~by:_ ~session:_ _ ~reply:_ -> Lwt.return_unit);
          plan = (fun ~by:_ ~conversation:_ _ ~reply:_ -> Lwt.return_unit);
        }
      in
      Lwt_main.run
        (Lwt.bind
           (Listener.start ~callback:(Integration.Hub.callback hub) ~root ~kept:(List.fold_left Filename.concat project [ ".teaide"; "gzipped" ]) ~log ~pty:(Pty.route hub)
              ~collab:
                (Collab.Relay.create ~log ~session ~dir:project
                   { owner = Result.get_ok (Collab.Person.Name.of_string "Sandbox"); remote = None })
              {
                relay = Relay.opened ~reach:(fun _ -> Lwt.return_ok Projects.Core.Here) ~ready:(fun _ -> Lwt.return_unit) ~connect:Relay.wire;
                handle = Commands.handle kernel elsewhere;
                owned = (fun ~call:_ ~integration:_ ~tool:_ ~arguments:_ ~reply:_ -> Lwt.return_unit);
                watch = Widgets.Host.watch host;
                display;
                reaches = (fun _ -> Display.Sent);
                layouts;
                team =
                  (let door =
                     Team.Door.create log ~session ~project ~org:(List.fold_left Filename.concat project [ ".teaide"; "team" ])
                       ~owner:{ handle = Team.Handle.of_name "Sandbox"; name = "Sandbox"; email = ""; team = ""; title = ""; layer = None; github = None }
                   in
                   Organization.team log ~session ~project ~config:(Filename.concat project ".teaide-config") ~door ~veil:(Team.Veil.create ~folder:project) hub ~pulls
                     {
                       diff =
                         (fun command ->
                           let refused = ref None in
                           Lwt.map
                             (fun () -> Option.fold ~none:(Ok ()) ~some:Result.error !refused)
                             (Commands.handle kernel elsewhere command ~runs:(fun _ -> Lwt.return_error Protocol.Owner_only) ~by:{ person = "sandbox"; name = "Sandbox" } ~reply:(function
                               | Protocol.Problem { problem } ->
                                   refused := Some problem;
                                   Lwt.return_unit
                               | _ -> Lwt.return_unit)));
                       layer = (fun proposal _ -> Error (Proposal_not_found { proposal }));
                       access = (fun ~by:_ access _ ~note:_ -> Error (Access_not_found { access }));
                     });
                standing = (fun () -> Trust.standing ~project);
                folder = project;
                host = (fun () -> "Owner");
                trusted =
                  (fun () ->
                    match Trust.grant ~project with
                    | Error (`Trust (Trust.Unwritable { path; report })) -> Lwt.return_error (Protocol.Trust_unsaved { path; report })
                    | Ok () -> Lwt.map Result.ok (Integration.Hub.reload hub));
                mcp = { tools = (fun () -> Integration.Surface.of_integrations []); placed = (fun _ -> None); asked = (fun ~said:_ _ -> Lwt.return Listener.Declined); resources = [] };
                pages = [ ("/llms.txt", Widgets.Llms.page) ];
                secret =
                  (fun ~integration ~variable value ->
                    Lwt.map
                      (Result.map_error (fun error -> Protocol.Secret_refused { integration; variable; report = Integration.Hub.said error }))
                      (Integration.Hub.keep_secret hub ~integration ~variable value));
                use =
                  (fun ~integration side ->
                    Lwt.map
                      (Result.map_error (fun error -> Protocol.Integration_unchanged { integration; report = Integration.Hub.said error }))
                      (Integration.Hub.choose hub ~integration side));
              })
           (fun started ->
             Printf.printf "%s\n%!" started.url;
             Integration.Hub.serving hub ~origin:started.origin;
             Lwt.async (fun () -> Widgets.Host.run host);
             Option.iter
               (fun folder ->
                 Lwt.async (fun () ->
                     Sys.readdir folder |> Array.to_list |> List.filter (fun file -> Filename.extension file = ".elm") |> List.sort compare
                     |> Lwt_list.iter_s (fun file ->
                            let name =
                              match String.index_opt file '-' with
                              | Some dash when dash > 0 && String.for_all (fun c -> c >= '0' && c <= '9') (String.sub file 0 dash) ->
                                  String.sub file (dash + 1) (String.length file - dash - 1)
                              | _ -> file
                            in
                            Lwt.bind (pause 2.5 3.5) (fun () ->
                                let text = In_channel.with_open_bin (Filename.concat folder file) In_channel.input_all in
                                Out_channel.with_open_bin (List.fold_left Filename.concat project [ "widgets"; name ]) (fun channel ->
                                    output_string channel text);
                                Lwt.return_unit))))
               drip;
             Lwt.async (fun () ->
                 Lwt.bind (pause 1. 1.5) (fun () ->
                     Lwt.join
                       [
                         goal (Protocol.Goal_id (fresh "g")) "Add CSV export of the report"
                           [ "Csv.encode"; "Report.export ~format"; "The /report.csv route"; "Export tests" ];
                         Lwt.bind (pause 3. 5.) (fun () ->
                             goal (Protocol.Goal_id (fresh "g")) "Sessions must expire"
                               [ "Session lifetime"; "The check in validate" ]);
                       ]));
             started.stopped))
