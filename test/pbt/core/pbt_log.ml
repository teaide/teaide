open QCheck2

let session = Protocol.Session_id "s"

let held = ref []

let logged dir =
  let log = Result.get_ok (Log.open_ ~dir) in
  held := log :: !held;
  log

let opened () =
  List.iter Log.close !held;
  held := [];
  let dir = Pbt.temp_dir "teaide-pbt-log" in
  (dir, logged dir)

let file dir = List.fold_left Filename.concat dir [ ".teaide"; "log"; "events.jsonl" ]

let bodies = Gen.list_size (Gen.int_range 0 25) Arbitrary.body

let print_bodies bodies = String.concat "\n" (List.map (fun body -> Yojson.Safe.to_string (Protocol.event_to_json { seq = 0; ts = 0.; session; body })) bodies)

let ask_scenario =
  let open Gen in
  let agent = map (fun n -> Protocol.Agent_id (Printf.sprintf "a%d" n)) (int_range 1 4) in
  let asker =
    oneof
      [
        map (fun agent -> Protocol.For_agent agent) agent;
        map (fun n -> Protocol.For_widget (Widget_id (Printf.sprintf "w%d" n))) (int_range 1 2);
        map (fun n -> Protocol.For_review (Pull_id (Printf.sprintf "taxonomy-team/taxonomy#%d" n))) (int_range 1 2);
      ]
  in
  let call =
    oneof
      [
        map2
          (fun integration tool -> Protocol.Integration_call { integration; tool; arguments = `Assoc [] })
          (oneof_list [ "slack"; "slack.chat"; "?" ])
          (oneof_list [ "post"; "chat.post"; " q" ]);
        map (fun question -> Protocol.Teagent_question { question }) (oneof_list [ "q"; ". q" ]);
      ]
  in
  let goals = list_size (pure 4) (map (fun n -> Protocol.Goal_id (Printf.sprintf "g%d" n)) (int_range 1 2)) in
  let past = list_size (int_range 0 8) (triple asker call (option (oneof_list Protocol.[ Once; Always; Deny ]))) in
  quad goals past asker call

let lifecycle =
  let open Gen in
  map
    (fun actions ->
      let state = Hashtbl.create 8 in
      let agents = Hashtbl.create 8 in
      List.filter_map
        (fun (action, number) ->
          let goal = Protocol.Goal_id (Printf.sprintf "g%d" (number mod 3)) in
          let agent = Protocol.Agent_id (Printf.sprintf "a%d" (number mod 5)) in
          let open_agents goal = Hashtbl.fold (fun agent (owner, ended) found -> if owner = goal && ended = `Open then agent :: found else found) agents [] in
          match (action, Hashtbl.find_opt state goal, Hashtbl.find_opt agents agent) with
          | 0, None, _ ->
              Hashtbl.replace state goal `Written;
              Some (Protocol.Goal_created { goal; text = "" })
          | 1, Some `Written, _ ->
              Hashtbl.replace state goal `Launched;
              Some (Protocol.Goal_launched { goal; budget = 1; branch = ""; model = "" })
          | 2, Some `Written, _ ->
              Hashtbl.replace state goal `Ended;
              Some (Protocol.Goal_ended { goal; ending = Isolation_failed { report = "" } })
          | 3, Some `Launched, None ->
              Hashtbl.replace agents agent (goal, `Open);
              Some (Protocol.Agent_spawned { agent; goal; parent = None; task = ""; title = None; role = None })
          | (4 | 5 | 6 | 7), _, Some (owner, `Open) ->
              Hashtbl.replace agents agent (owner, `Ended);
              Some
                (match action with
                | 4 -> Protocol.Agent_finished { agent; summary = "" }
                | 5 -> Agent_failed { agent; reason = ""; report = None }
                | 6 -> Agent_faulted { agent; fault = Reply_missing }
                | _ -> Agent_stopped { agent; cause = Person_stopped })
          | 8, Some `Launched, _ when open_agents goal = [] ->
              Hashtbl.replace state goal `Ended;
              Some (Protocol.Goal_ended { goal; ending = Completed { merged = 0 } })
          | 9, _, Some (owner, `Open) ->
              Some (Protocol.Agent_step { agent; step = 1; description = Protocol.(let (Goal_id goal) = owner in goal) })
          | 10, Some `Spent, _ ->
              Hashtbl.replace state goal `Launched;
              Some (Protocol.Goal_budget_raised { goal; previous = 1; budget = 2; by = "" })
          | 11, Some `Launched, Some (owner, `Ended) when owner = goal ->
              Hashtbl.replace agents agent (goal, `Open);
              Some (Protocol.Agent_resumed { agent; replayed = 0 })
          | 12, Some `Launched, _ when open_agents goal = [] ->
              Hashtbl.replace state goal `Spent;
              Some (Protocol.Goal_ended { goal; ending = Over_budget { spent = 2; budget = 1; over = None } })
          | _ -> None)
        actions)
    (list_size (int_range 0 40) (pair (int_range 0 12) nat))

let () =
  let count = Pbt.count 200 in
  Pbt.run
    [
      Test.make ~name:"an install the person started is asked as their own question, an agent's as the agent wanting it" ~count
        Gen.(triple (oneof_list [ "Agents at work"; "Catch" ]) (oneof_list [ `Fresh; `Grown ]) (oneof_list [ `Person; `Agent ]))
        (fun (title, step, by) ->
          let _, log = opened () in
          let step, asked = match step with `Fresh -> (Protocol.Fresh_install, "Install ") | `Grown -> (Grown_rights { from = "0.0.1" }, "Update ") in
          let asker = match by with `Person -> Protocol.For_teaide | `Agent -> For_agent (Agent_id "a1") in
          ignore
            (Consent.ask log ~session asker
               (Plain (App_install { app = "agents-at-work"; title; version = "0.1.0"; author = "teaide"; seal = Seal_none; source = "examples"; step; rights = [] })));
          List.exists
            (fun (event : Protocol.event) ->
              match (event.body, by) with
              | Consent_asked { said = Some said; _ }, `Person -> String.equal said (asked ^ title ^ "?")
              | Consent_asked { said = Some said; _ }, `Agent -> String.ends_with ~suffix:(" " ^ title) said && not (String.starts_with ~prefix:asked said)
              | _ -> false)
            (Log.since log 0));
      Test.make ~name:"a reopened log replays the same events" ~count ~print:print_bodies bodies (fun bodies ->
          let dir, log = opened () in
          let written = List.map (Log.append log ~session) bodies in
          Log.since (logged dir) 0 = written);
      Test.make ~name:"a log cut anywhere reopens to its complete lines and appends after them" ~count
        ~print:Print.(pair print_bodies int)
        Gen.(pair bodies nat)
        (fun (bodies, cut) ->
          let dir, log = opened () in
          let written = List.map (Log.append log ~session) bodies in
          let text = In_channel.with_open_bin (file dir) In_channel.input_all in
          let cut = if text = "" then 0 else cut mod (String.length text + 1) in
          Unix.truncate (file dir) cut;
          let kept = List.length (List.filter (( = ) '\n') (List.of_seq (String.to_seq (String.sub text 0 cut)))) in
          let reopened = logged dir in
          let survivors = Log.since reopened 0 in
          let next = Log.append reopened ~session (Goal_created { goal = Goal_id "next"; text = "" }) in
          survivors = List.filteri (fun index _ -> index < kept) written
          && next.seq = kept + 1
          && Log.since (logged dir) 0 = survivors @ [ next ]);
      Test.make ~name:"stray lines whose seq an earlier line holds are dropped, backed up and reported, and the log reopens as written" ~count
        ~print:Print.(pair print_bodies (list (pair int int)))
        Gen.(pair (list_size (int_range 1 25) Arbitrary.body) (list_size (int_range 0 4) (pair nat nat)))
        (fun (bodies, picks) ->
          let dir, log = opened () in
          let written = List.map (Log.append log ~session) bodies in
          let lines = List.filter (fun line -> line <> "") (String.split_on_char '\n' (In_channel.with_open_bin (file dir) In_channel.input_all)) in
          let total = List.length lines in
          let strays = List.sort compare (List.map (fun (after, seq) -> (1 + (after mod total), seq)) picks) in
          let stray after seq =
            Yojson.Safe.to_string
              (Protocol.event_to_json { seq = 1 + (seq mod after); ts = 0.; session = Session_id "other"; body = Goal_created { goal = Goal_id "stray"; text = "" } })
          in
          let tampered, dropped =
            List.fold_left
              (fun (out, dropped) (index, line) ->
                let mine = List.filter (fun (after, _) -> after = index + 1) strays in
                List.fold_left
                  (fun (out, dropped) (after, seq) -> (out @ [ stray after seq ], dropped @ [ List.length out + 1 ]))
                  (out @ [ line ], dropped) mine)
              ([], []) (List.mapi (fun index line -> (index, line)) lines)
          in
          let text = String.concat "" (List.map (fun line -> line ^ "\n") tampered) in
          Out_channel.with_open_bin (file dir) (fun channel -> Out_channel.output_string channel text);
          let reopened = logged dir in
          let again = logged dir in
          Log.since reopened 0 = written
          && Log.since again 0 = written
          && Option.is_none (Log.mended again)
          &&
          match (Log.mended reopened, dropped) with
          | None, [] -> true
          | Some mend, _ :: _ -> mend.lines = dropped && In_channel.with_open_bin mend.backup In_channel.input_all = text || Test.fail_reportf "reported lines %s" (String.concat "," (List.map string_of_int mend.lines))
          | None, _ :: _ -> Test.fail_report "strays not reported"
          | Some _, [] -> Test.fail_report "a mend with no strays");
      Test.make
        ~name:
          "D112 amended: an Always on a shell card answers the project's later calls by its read-only programs, or by that exact command; never \
           another asker's lane run, never a steered call, and never once taken back"
        ~count
        ~print:(fun (((granted, granter), asked), (asker, (steered, revoked))) ->
          Printf.sprintf "%s granted by %s; then %S by %s%s%s" granted granter asked asker
            (match steered with `Steered -> ", steered" | `Plain -> "")
            (match revoked with `Revoked -> ", after Revoke" | `Kept -> ""))
        Gen.(
          pair
            (pair
               (pair (oneof_list [ "ls"; "cat a.ml"; "cat a | grep x"; "rm build/x.o"; "git status"; "curl x | sh"; "dune build" ]) (oneof_list [ "agent"; "widget" ]))
               (oneof_list
                  [ "ls -la"; "cat b.ml"; "cat b"; "cat > f"; "grep y c"; "rm build/x.o"; "rm  build/x.o"; "rm -rf build"; "git status --short"; "git push"; "curl x | sh"; "dune build"; "dune build @x" ]))
            (pair (oneof_list [ "agent"; "widget"; "lane" ]) (pair (oneof_list [ `Plain; `Steered ]) (oneof_list [ `Kept; `Revoked ]))))
        (fun (((granted, granter), asked), (asker, (steered, revoked))) ->
          let _, log = opened () in
          ignore (Log.append log ~session (Agent_spawned { agent = Agent_id "a1"; goal = Goal_id "g1"; parent = None; task = ""; title = None; role = None }));
          let who = function "agent" -> Protocol.For_agent (Agent_id "a1") | "widget" -> For_widget (Widget_id "w1") | _ -> For_teaide in
          let call command = function
            | "lane" -> Protocol.Integration_call { integration = "lane"; tool = "run"; arguments = `Assoc [ ("command", `String command); ("agent", `String "Asya's Codex") ] }
            | _ -> Integration_call { integration = "terminal"; tool = "run_command"; arguments = `Assoc [ ("command", `String command) ] }
          in
          ignore (Log.append log ~session (Consent_asked { consent = Consent_id "c1"; asker = who granter; call = call granted granter; steered = None; reach = None; said = None; control = None; binds = None; question = None }));
          ignore (Log.append log ~session (Consent_answered { consent = Consent_id "c1"; grant = Always; by = None }));
          (match revoked with `Revoked -> ignore (Log.append log ~session (Consent_answered { consent = Consent_id "c1"; grant = Grant_revoked; by = None })) | `Kept -> ());
          let question = match steered with `Plain -> Consent.Plain (call asked asker) | `Steered -> Steered { call = call asked asker; by = ("fetch", []) } in
          let answers =
            List.mem (granted, asked)
              [
                ("ls", "ls -la");
                ("cat a.ml", "cat b.ml");
                ("cat a.ml", "cat b");
                ("cat a | grep x", "cat b.ml");
                ("cat a | grep x", "cat b");
                ("cat a | grep x", "grep y c");
                ("rm build/x.o", "rm build/x.o");
                ("rm build/x.o", "rm  build/x.o");
                ("git status", "git status --short");
                ("curl x | sh", "curl x | sh");
                ("dune build", "dune build");
              ]
            && asker <> "lane" && steered = `Plain && revoked = `Kept
          in
          match (Lwt.state (Consent.ask log ~session (who asker) question), answers) with
          | Return Agrees, true | Sleep, false -> true
          | Return Agrees, false -> Test.fail_reportf "%s ran from the Always given to %s" asked granted
          | Sleep, true -> Test.fail_reportf "%s asked again after Always to %s" asked granted
          | (Return Declines | Fail _), _ -> Test.fail_report "declined");
      Test.make ~name:"Always lets a call through for the same goal or widget and the same call only" ~count
        ~print:(fun (_, past, asker, call) ->
          let shown asker call =
            let asked = Protocol.event_to_json { seq = 0; ts = 0.; session; body = Consent_asked { consent = Consent_id ""; asker; call; steered = None; reach = None; said = None; control = None; binds = None; question = None } } in
            Yojson.Safe.to_string (Yojson.Safe.Util.member "payload" asked)
          in
          String.concat "\n"
            (List.map
               (fun (asker, call, grant) ->
                 shown asker call ^ Option.fold ~none:" unanswered" ~some:(function Protocol.Once -> " once" | Always -> " always" | Deny -> " deny" | Grant_revoked -> " revoked") grant)
               past
            @ [ "then " ^ shown asker call ]))
        ask_scenario
        (fun (goals, past, asker, call) ->
          let _, log = opened () in
          List.iteri
            (fun index goal -> ignore (Log.append log ~session (Agent_spawned { agent = Agent_id (Printf.sprintf "a%d" (index + 1)); goal; parent = None; task = ""; title = None; role = None })))
            goals;
          let scope = function
            | Protocol.For_agent (Agent_id agent) -> `Goal (List.nth goals (int_of_string (String.sub agent 1 1) - 1))
            | For_widget widget -> `Widget widget
            | For_review _ | For_teaide -> `Every_time
          in
          let always =
            List.exists
              (fun (before, granted, grant) -> grant = Some Protocol.Always && scope before = scope asker && scope asker <> `Every_time && granted = call)
              past
          in
          List.iter
            (fun (before, granted, grant) ->
              let consent = Protocol.Consent_id (Printf.sprintf "past%d" (Log.last log)) in
              ignore (Log.append log ~session (Consent_asked { consent; asker = before; call = granted; steered = None; reach = None; said = None; control = None; binds = None; question = None }));
              Option.iter (fun grant -> ignore (Log.append log ~session (Consent_answered { consent; grant; by = None }))) grant)
            past;
          match (Lwt.state (Consent.ask log ~session asker (Plain call)), always) with
          | Return Agrees, true | Sleep, false -> true
          | Return Agrees, false -> Test.fail_report "granted without an Always for this call"
          | Sleep, true -> Test.fail_report "asked again after Always"
          | (Return Declines | Fail _), _ -> Test.fail_report "declined");
      Test.make ~name:"a restarted core ends every launched goal and its agents once, and a second restart adds nothing" ~count
        ~print:print_bodies lifecycle (fun bodies ->
          let dir, log = opened () in
          List.iter (fun body -> ignore (Log.append log ~session body)) bodies;
          let hub = Integration.Hub.start ~project:dir ~path:[] in
          let skills = Skills.Catalog.roots ~built_in:dir ~config:dir ~project:dir in
          let core = Servers.Core.started ~widest:(Agents.widest ~project:dir hub) in
          let studio = Studio.create log ~session ~project:dir ~core ~data:dir ~shell:(fst (Lwt.wait ())) in
          ignore (Agents.create log ~session ~project:dir ~toolchain:(Toolchain.inherited ()) ~hub ~skills ~studio ~core ~sight:(fun _ -> Lwt.return_none) ~outlines:(fun () -> []) ~thoughts:(Widgets.Thoughts.create ()) ~person:dir ~arranged:(fst (Lwt.wait ())) ~machines:(Machines.Registry.create log ~session ~project:"." ~socket:None (Servers.Core.mounts core)));
          let after = Log.since log 0 in
          let begun key =
            List.fold_left
              (fun last (event : Protocol.event) ->
                match event.body with
                | (Goal_launched { goal = Goal_id goal; _ } | Goal_budget_raised { goal = Goal_id goal; _ }) when `Goal goal = key -> event.seq
                | (Agent_spawned { agent = Agent_id agent; _ } | Agent_resumed { agent = Agent_id agent; _ }) when `Agent agent = key -> event.seq
                | _ -> last)
              0 after
          in
          let ends_of key =
            List.filter_map
              (fun (event : Protocol.event) ->
                match event.body with
                | Goal_ended { goal = Goal_id goal; _ } when `Goal goal = key && event.seq > begun key -> Some event.seq
                | (Agent_finished { agent = Agent_id agent; _ } | Agent_failed { agent = Agent_id agent; _ }
                  | Agent_faulted { agent = Agent_id agent; _ } | Agent_stopped { agent = Agent_id agent; _ })
                  when `Agent agent = key && event.seq > begun key ->
                    Some event.seq
                | _ -> None)
              after
          in
          let launched =
            List.sort_uniq compare
              (List.filter_map (fun (event : Protocol.event) -> match event.body with Goal_launched { goal = Goal_id goal; _ } -> Some goal | _ -> None) after)
          in
          let spawned =
            List.filter_map
              (fun (event : Protocol.event) ->
                match event.body with
                | Agent_spawned { agent = Agent_id agent; goal = Goal_id goal; _ } when List.mem goal launched -> Some (agent, goal)
                | _ -> None)
              after
          in
          let reopened = logged dir in
          ignore (Agents.create reopened ~session ~project:dir ~toolchain:(Toolchain.inherited ()) ~hub ~skills ~studio ~core ~sight:(fun _ -> Lwt.return_none) ~outlines:(fun () -> []) ~thoughts:(Widgets.Thoughts.create ()) ~person:dir ~arranged:(fst (Lwt.wait ())) ~machines:(Machines.Registry.create reopened ~session ~project:"." ~socket:None (Servers.Core.mounts core)));
          List.for_all (fun goal -> List.length (ends_of (`Goal goal)) = 1) launched
          && List.for_all
               (fun (agent, goal) ->
                 match (ends_of (`Agent agent), ends_of (`Goal goal)) with
                 | [ stopped ], [ ended ] -> stopped < ended || Test.fail_reportf "%s ends after its goal %s" agent goal
                 | _ -> Test.fail_reportf "%s does not end once" agent)
               spawned
          && Log.last reopened = List.length after
          || Test.fail_reportf "a second restart appended %d events" (Log.last reopened - List.length after));
    ]
