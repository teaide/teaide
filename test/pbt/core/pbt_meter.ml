open QCheck2

(** One replayed turn: the bytes of its prompt, the share of a token per two bytes its input takes, and what it writes. *)
type turn = { prompt : int; share : int; output : int }

(** Where the arranger is when the person stops its goal: on its first turn, or on its second after one it could not read. *)
type stop = On_first | On_second of { input : int; output : int }

(** Whom the person stops, once that many turns were asked: the goal, or, when it has more than one part, first one of
    them and then the goal. *)
type halt = Goal_at of int | Part_then_goal of { at : int; part : int }

let session = Protocol.Session_id "s"

let project name script =
  let dir = Filename.temp_dir name "" in
  Unix.mkdir (Filename.concat dir ".teaide") 0o755;
  Out_channel.with_open_bin (List.fold_left Filename.concat dir [ ".teaide"; "model.json" ]) (fun channel ->
      Out_channel.output_string channel {|{"provider": "replay", "script": "replay.json"}|});
  Yojson.Safe.to_file (Filename.concat dir "replay.json") script;
  dir

let rec until ~seconds probe =
  Option.fold ~some:Lwt.return_some
    ~none:(match seconds > 0. with true -> Lwt.bind (Lwt_unix.sleep 0.02) (fun () -> until ~seconds:(seconds -. 0.02) probe) | false -> Lwt.return_none)
    (probe ())

let agents_in dir =
  let log = Result.get_ok (Log.open_ ~dir) in
  let hub = Integration.Hub.start ~project:dir ~path:[] in
  let skills = Skills.Catalog.roots ~built_in:dir ~config:dir ~project:dir in
  let core = Servers.Core.started ~widest:(Agents.widest ~project:dir hub) in
  let studio = Studio.create log ~session ~project:dir ~core ~data:dir ~shell:(fst (Lwt.wait ())) in
  let layouts = Layout.Store.open_ log ~session ~owner:(Person_id "owner") ~dir in
  ( log,
    Agents.create log ~session ~project:dir ~toolchain:(Toolchain.inherited ()) ~hub ~skills ~studio ~core ~sight:(fun _ -> Lwt.return_none)
      ~outlines:(fun () -> []) ~thoughts:(Widgets.Thoughts.create ())
      ~person:dir
      ~arranged:(Lwt.return { Agents.layouts; person = Person_id "owner"; first = "Agents"; seen = (fun () -> Self.Catalogue.unseen) }) ~machines:(Machines.Registry.create log ~session ~project:"." ~socket:None (Servers.Core.mounts core)) )

let asked dir turns =
  let received = List.fold_left Filename.concat dir [ ".teaide"; "replay"; "received.jsonl" ] in
  until ~seconds:5. (fun () ->
      match In_channel.with_open_bin received In_channel.input_lines with
      | lines when List.length lines >= turns -> Some ()
      | _ | (exception Sys_error _) -> None)

let ended log goal =
  until ~seconds:5. (fun () ->
      List.find_map (fun (event : Protocol.event) -> match event.body with Goal_ended { goal = ended; ending } when ended = goal -> Some ending | _ -> None) (Log.since log 0))

let ticked log ~since =
  List.filter_map (fun (event : Protocol.event) -> match event.body with Budget_tick { agent; _ } -> Some agent | _ -> None) (Log.since log since)

let () =
  let system = "You judge one version." in
  let subject index = Printf.sprintf "turn %d" index in
  let turns =
    let open Gen in
    list_size (int_range 1 12)
      (map (fun (prompt, share, output) -> { prompt; share; output }) (triple (int_range 0 40_000) (int_range 0 100) (int_range 0 30_000)))
  in
  let stops =
    let open Gen in
    oneof [ pure On_first; map (fun (input, output) -> On_second { input; output }) (pair (int_range 0 5_000) (int_range 0 5_000)) ]
  in
  Pbt.run
    [
      Test.make ~name:"a folder under the project is granted as a folder of it, any other as a root of its own" ~count:(Pbt.count 300)
        Gen.(
          pair
            (list_size (int_range 1 3) (oneof_list [ "home"; "me"; "p"; "a b" ]))
            (pair (list_size (int_range 1 3) (oneof_list [ ".config"; "teaide"; "widgets"; "x" ])) (oneof_list [ `Under; `Beside ])))
        (fun (project, (names, where)) ->
          let project = "/" ^ String.concat "/" project in
          match where with
          | `Under -> Servers.Root.placed ~project (String.concat "/" (project :: names)) = Inside names
          | `Beside ->
              let folder = String.concat "/" ((project ^ "-other") :: names) in
              Servers.Root.placed ~project folder = Outside folder);
      Test.make
        ~name:
          "a goal's job charges each turn what it took, whatever the replayed turns take: a turn whose estimate missed passes the \
           quota at most once and nothing is answered after it, and its meter reads the job"
        ~count:(Pbt.count 100)
        ~print:(fun (quota, turns) ->
          Printf.sprintf "quota %d: %s" quota
            (String.concat "; " (List.map (fun turn -> Printf.sprintf "%d bytes, %d%%, %d out" turn.prompt turn.share turn.output) turns)))
        (Gen.pair (Gen.int_range 0 80_000) turns)
        (fun (quota, turns) ->
          let input turn = (String.length system + turn.prompt) / 2 * turn.share / 100 in
          let dir =
            project "teaide-pbt-meter"
              (`Assoc
                [
                  ( "critiques",
                    `List
                      (List.mapi
                         (fun index turn ->
                           `Assoc
                             [
                               ("subject", `String (subject index));
                               ("turns", `List [ `Assoc [ ("reply", `String "First"); ("input", `Int (input turn)); ("output", `Int turn.output) ] ]);
                             ])
                         turns) );
                ])
          in
          let model = match Model.read ~project:dir with Ok model -> model | Error _ -> failwith "the replay model did not load" in
          let job =
            Job.root ~clock:Lwt_unix.sleep ~journal:Job.Journal.unkept (Os.only [ Os.Model ] (Os.granted dir ~net:[]))
              (Result.get_ok (Job.Quota.of_limits ~steps:max_int ~tokens:quota ~seconds:max_int ~shells:max_int))
          in
          let charged = ref 0 in
          let meter =
            Servers.Meter.metered model job
              ~charged:(fun ({ usage; _ } : Servers.Meter.spent) ->
                charged := !charged + Servers.Meter.charged ~fresh:(usage.input + usage.written) ~cached:usage.cached ~output:usage.output)
              ~heard:ignore
          in
          let ended =
            List.mapi
              (fun index turn ->
                let before = !charged in
                let replied =
                  Lwt_main.run
                    (Servers.Meter.turn meter ~cue:(Critiquing { subject = subject index }) ~system [ { Llm.role = User; parts = [ Text (String.make turn.prompt 'x') ] } ])
                in
                ( (match replied with
                  | Ok _ -> `Answered
                  | Error (`Killed _) when !charged = before -> `Killed
                  | Error (`Killed _) -> `Charged_when_killed
                  | Error (`Model _) -> `Failed),
                  !charged ))
              turns
          in
          let outcomes = List.map fst ended in
          let rec settled = function
            | [] -> true
            | `Killed :: rest -> List.for_all (fun outcome -> outcome = `Killed) rest
            | `Answered :: rest -> settled rest
            | (`Charged_when_killed | `Failed) :: _ -> false
          in
          let rec once_past = function
            | [] -> true
            | (_, after) :: rest when after > quota -> List.for_all (fun (outcome, _) -> outcome = `Killed) rest
            | _ :: rest -> once_past rest
          in
          (settled outcomes || Test.fail_report "a turn failed, was charged although killed, or answered after one was killed")
          && (once_past ended || Test.fail_reportf "a turn ran after the job passed its quota %d" quota)
          && (Job.left job Tokens = max 0 (quota - !charged) || Test.fail_reportf "the job has %d left, the meter says %d" (Job.left job Tokens) (quota - !charged))
          && ((List.mem `Killed outcomes || !charged > quota)
              = (Lwt.state (Job.ended job) = Return (Job.Spent { counted = Tokens; over = max 0 (!charged - quota) }))
             || Test.fail_report "a killed turn or a passed quota and a spent job, by what passed it, do not go together"));
      Test.make
        ~name:
          "a known prompt is estimated at a tenth while the provider's cache keeps it, and at full price once [cache_life] \
           seconds passed since the turn that used it"
        ~count:(Pbt.count 300)
        ~print:(fun ((prompt, cached, written), (life, waited)) ->
          Printf.sprintf "prompt %d (%d cached, %d written), cache life %g s, next turn %g s later" prompt cached written life waited)
        Gen.(
          pair
            (map (fun (prompt, cached, written) -> (prompt + cached + written, cached, written)) (triple (int_range 0 50_000) (int_range 0 50_000) (int_range 1 50_000)))
            (bind (oneof_list [ 300.; 3600. ]) (fun life ->
                 map (fun waited -> (life, waited)) (oneof [ pure life; pure (life -. 0.001); float_range 0. (2. *. life) ]))))
        (fun ((prompt, cached, written), (life, waited)) ->
          let estimated usage =
            let now = ref 0. in
            let limits = ref [] in
            let model =
              Server.Model.served ~longest:(max_int / 4) ~cache_life:life
                ~clock:(fun () -> !now)
                (fun ~system:_ ~limit _ ->
                  limits := limit :: !limits;
                  Lwt.return_ok { Llm.text = "Seen."; usage })
            in
            let job =
              Job.root ~clock:Lwt_unix.sleep ~journal:Job.Journal.unkept (Os.only [ Os.Model ] (Os.granted (Filename.get_temp_dir_name ()) ~net:[]))
                (Result.get_ok (Job.Quota.of_limits ~steps:max_int ~tokens:10_000_000 ~seconds:max_int ~shells:max_int))
            in
            let asked = { Llm.role = User; parts = [ Text "Look at the widget." ] } in
            ignore (Lwt_main.run (Server.Model.turn model job ~system [ asked ]));
            now := waited;
            let left = Job.left job Tokens in
            ignore
              (Lwt_main.run
                 (Server.Model.turn model job ~system [ asked; { role = Assistant; parts = [ Text "Seen." ] }; { role = User; parts = [ Text "And now?" ] } ]));
            Option.map (fun limit -> left - limit) (List.nth_opt !limits 0)
          in
          let cold = estimated { Llm.input = prompt; cached = 0; written = 0; output = 10 }
          and warm = estimated { Llm.input = prompt - cached - written; cached; written; output = 10 } in
          match (cold, warm, waited < life) with
          | Some cold, Some warm, true -> warm - cold = ((prompt + 9) / 10) - prompt || Test.fail_reportf "estimated %d cold, %d warm" cold warm
          | Some cold, Some warm, false -> warm = cold || Test.fail_reportf "estimated %d cold, %d past its cache life" cold warm
          | _ -> Test.fail_report "a turn was not asked");
      Test.make ~name:"Stop during a pending model turn ends the goal as stopped, with nothing charged after the stop"
        ~count:(Pbt.count 20)
        ~print:(function On_first -> "stopped on the first turn" | On_second { input; output } -> Printf.sprintf "stopped on the second, after %d in and %d out" input output)
        stops
        (fun stop ->
          let words = "move the terminal into the bottom dock of my layout" in
          let dir =
            project "teaide-pbt-stop"
              (`Assoc
                [
                  ( "arrangements",
                    `List
                      [
                        `Assoc
                          [
                            ("words", `String words);
                            ( "turns",
                              `List
                                ((match stop with
                                 | On_first -> []
                                 | On_second { input; output } -> [ `Assoc [ ("reply", `String "Not JSON."); ("input", `Int input); ("output", `Int output) ] ])
                                @ [ `Assoc [ ("reply", `String "{}"); ("input", `Int 7); ("output", `Int 7); ("wait", `String "never") ] ]) );
                          ];
                      ] );
                ])
          in
          let log, agents = agents_in dir in
          match Agents.start agents ~where:Core_folder ~context:[] ~by:None words with
          | Error problem -> Test.fail_reportf "refused: %s" (Yojson.Basic.to_string (Protocol.problem_to_json problem))
          | Ok goal -> (
              match Lwt_main.run (asked dir (match stop with On_first -> 1 | On_second _ -> 2)) with
              | None -> Test.fail_report "the arranger never asked the model"
              | Some () -> (
                  let stopped_at = Log.last log in
                  match Agents.stop_goal agents goal with
                  | Error _ -> Test.fail_report "the goal was not running when it was stopped"
                  | Ok () -> (
                      let ending = Lwt_main.run (ended log goal) in
                      let ticks_after = ticked log ~since:stopped_at in
                      match (ending, ticks_after) with
                      | None, _ -> Test.fail_report "the goal did not end within 5 s of the stop"
                      | Some Stopped, [] -> true
                      | Some Stopped, _ :: _ -> Test.fail_reportf "%d tokens ticks came after the stop" (List.length ticks_after)
                      | Some other, _ -> Test.fail_reportf "the goal ended as %s" (Yojson.Basic.to_string (Protocol.goal_ending_to_json other))))));
      Test.make ~name:"for any interleaving of agent steps and a Stop, nothing is charged to the goal's job after the stop and the goal ends Stopped"
        ~count:(Pbt.count 8)
        ~print:(fun (programs, halt) ->
          Printf.sprintf "programs per part %s, %s" (String.concat "," (List.map string_of_int programs))
            (match halt with
            | Goal_at at -> Printf.sprintf "the goal stopped after %d turns asked" at
            | Part_then_goal { at; part } -> Printf.sprintf "part %d stopped after %d turns asked, then the goal" part at))
        (Gen.bind
           (Gen.list_size (Gen.int_range 1 3) (Gen.int_range 0 2))
           (fun programs ->
             let total = 2 + List.fold_left (fun sum count -> sum + count + 1) 0 programs in
             let goal = Gen.map (fun at -> Goal_at at) (Gen.int_range 1 total) in
             Gen.map
               (fun halt -> (programs, halt))
               (match programs with
               | [ _ ] -> goal
               | _ -> Gen.oneof [ goal; Gen.map2 (fun at part -> Part_then_goal { at; part }) (Gen.int_range 1 total) (Gen.int_range 0 (List.length programs - 1)) ])))
        (fun (programs, halt) ->
          let parts = List.mapi (fun index count -> (List.nth [ "alpha"; "bravo"; "charlie" ] index, count)) programs in
          let turn reply = `Assoc [ ("reply", `String reply); ("input", `Int 50); ("output", `Int 10) ] in
          let program =
            String.concat "\n"
              [
                "Counting the files.";
                "";
                "```elm";
                "module Main exposing (main)";
                "";
                "import Agent exposing (..)";
                "";
                "";
                "main : Task String String";
                "main =";
                "    grep { pattern = \"x\", glob = \"**\" }";
                "        |> map (\\found -> String.fromInt (List.length found))";
                "```";
              ]
          in
          let plan =
            `Assoc
              ([
                 ("target", `String "project");
                 ( "tasks",
                   `List
                     (List.map
                        (fun (name, _) ->
                          `Assoc [ ("title", `String (String.capitalize_ascii name ^ " part")); ("brief", `String ("Rename the helpers of the " ^ name ^ " module.")) ])
                        parts) );
               ]
              @ match parts with [ _ ] -> [] | _ -> [ ("split", `String "The modules are independent and each is big.") ])
          in
          let dir =
            project "teaide-pbt-agents"
              (`Assoc
                [
                  ( "goals",
                    `List
                      [
                        `Assoc
                          [
                            ("goal", `String "rename the helpers");
                            ("planner", `List [ turn program; turn (Yojson.Safe.to_string plan) ]);
                            ( "parts",
                              `List
                                (List.map
                                   (fun (name, count) ->
                                     `Assoc
                                       [
                                         ("part", `String (name ^ " module"));
                                         ( "turns",
                                           `List
                                             (List.init count (fun _ -> turn program)
                                             @ [ `Assoc [ ("reply", `String "Done."); ("input", `Int 5); ("output", `Int 5); ("wait", `String "never") ] ]) );
                                       ])
                                   parts) );
                          ];
                      ] );
                ])
          in
          List.iter
            (fun arguments ->
              match Unix.system (Filename.quote_command "git" ("-C" :: dir :: arguments) ^ " >/dev/null 2>&1") with
              | Unix.WEXITED 0 -> ()
              | _ -> failwith ("git " ^ String.concat " " arguments))
            [ [ "init"; "-q" ]; [ "-c"; "user.name=t"; "-c"; "user.email=t@t"; "commit"; "-q"; "--allow-empty"; "-m"; "start" ] ];
          let log, agents = agents_in dir in
          let spawned () =
            List.filter_map
              (fun (event : Protocol.event) -> match event.body with Agent_spawned { agent; parent = Some _; _ } -> Some agent | _ -> None)
              (Log.since log 0)
          in
          let settled agent =
            List.exists
              (fun (event : Protocol.event) ->
                match event.body with
                | Agent_stopped { agent = settled; _ } | Agent_finished { agent = settled; _ } | Agent_faulted { agent = settled; _ } | Agent_failed { agent = settled; _ } ->
                    settled = agent
                | _ -> false)
              (Log.since log 0)
          in
          match Agents.start agents ~where:Core_folder ~context:[] ~by:None "Rename the helpers in every module" with
          | Error problem -> Test.fail_reportf "refused: %s" (Yojson.Basic.to_string (Protocol.problem_to_json problem))
          | Ok goal -> (
              match Lwt_main.run (asked dir (match halt with Goal_at at | Part_then_goal { at; _ } -> at)) with
              | None -> Test.fail_report "the agents never asked the model that many turns"
              | Some () -> (
                  let part =
                    match halt with
                    | Goal_at _ -> None
                    | Part_then_goal { part; _ } ->
                        Option.map
                          (fun agent ->
                            let since = Log.last log in
                            ignore (Agents.stop_agent agents agent);
                            (agent, since, Lwt_main.run (until ~seconds:5. (fun () -> match settled agent with true -> Some () | false -> None))))
                          (List.nth_opt (spawned ()) part)
                  in
                  let stopped_at = Log.last log in
                  match Agents.stop_goal agents goal with
                  | Error _ -> Test.fail_report "the goal was not running when it was stopped"
                  | Ok () -> (
                      let ending = Lwt_main.run (ended log goal) in
                      let unsettled = List.filter (fun agent -> not (settled agent)) (spawned ()) in
                      match (ending, ticked log ~since:stopped_at, part, unsettled) with
                      | None, _, _, _ -> Test.fail_report "the goal did not end within 5 s of the stop"
                      | Some Stopped, [], None, [] -> true
                      | Some Stopped, [], Some (_, _, None), [] -> Test.fail_report "the stopped part did not end within 5 s of its stop"
                      | Some Stopped, [], Some (agent, since, Some ()), [] -> (
                          match List.filter (fun ticked -> ticked = agent) (ticked log ~since) with
                          | [] -> true
                          | late -> Test.fail_reportf "%d ticks of the stopped part came after its stop" (List.length late))
                      | Some Stopped, (_ :: _ as late), _, _ -> Test.fail_reportf "%d ticks came after the goal's stop" (List.length late)
                      | Some Stopped, [], _, _ :: _ -> Test.fail_reportf "%d parts never ended" (List.length unsettled)
                      | Some other, _, _, _ -> Test.fail_reportf "the goal ended as %s" (Yojson.Basic.to_string (Protocol.goal_ending_to_json other))))));
    ]
