open QCheck2

(** One replayed turn: the bytes of its prompt, the share of a token per two bytes its input takes, and what it writes. *)
type turn = { prompt : int; share : int; output : int }

(** Where the arranger is when the person stops its goal: on its first turn, or on its second after one it could not read. *)
type stop = On_first | On_second of { input : int; output : int }

let session = Protocol.Session_id "s"

let project name script =
  let dir = Filename.temp_dir name "" in
  Unix.mkdir (Filename.concat dir ".teaide") 0o755;
  Out_channel.with_open_bin (List.fold_left Filename.concat dir [ ".teaide"; "model.json" ]) (fun channel ->
      Out_channel.output_string channel {|{"provider": "replay", "script": "replay.json"}|});
  Yojson.Safe.to_file (Filename.concat dir "replay.json") script;
  dir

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
      Test.make ~name:"a goal's job charges its turns no more than its quota, whatever the replayed turns take, and its meter reads the job"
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
            Servers.Meter.metered model job ~charged:(fun (usage : Llm.usage) -> charged := !charged + usage.input + usage.cached + usage.written + usage.output)
          in
          let ended =
            List.mapi
              (fun index turn ->
                let before = !charged in
                let replied =
                  Lwt_main.run
                    (Servers.Meter.turn meter ~cue:(Critiquing { subject = subject index }) ~system [ { Llm.role = User; text = String.make turn.prompt 'x' } ])
                in
                match replied with
                | Ok _ -> `Answered
                | Error (`Killed _) when !charged = before -> `Killed
                | Error (`Killed _) -> `Charged_when_killed
                | Error (`Model _) -> `Failed)
              turns
          in
          let rec settled = function
            | [] -> true
            | `Killed :: rest -> List.for_all (fun outcome -> outcome = `Killed) rest
            | `Answered :: rest -> settled rest
            | (`Charged_when_killed | `Failed) :: _ -> false
          in
          (!charged <= quota || Test.fail_reportf "charged %d over the quota %d" !charged quota)
          && (settled ended || Test.fail_report "a turn failed, was charged although killed, or answered after one was killed")
          && (Job.left job Tokens = quota - !charged || Test.fail_reportf "the job has %d left, the meter says %d" (Job.left job Tokens) (quota - !charged))
          && ((List.mem `Killed ended = (Lwt.state (Job.ended job) = Return (Job.Spent Tokens))) || Test.fail_report "a killed turn and a spent job do not go together"));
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
          let log = Result.get_ok (Log.open_ ~dir) in
          let hub = Integration.Hub.start ~project:dir ~path:[] in
          let skills = Skills.Catalog.roots ~built_in:dir ~config:dir ~project:dir in
          let studio = Studio.create log ~session ~project:dir ~data:dir ~shell:(fst (Lwt.wait ())) in
          let layouts = Layout.Store.open_ log ~session ~owner:(Person_id "owner") ~dir in
          let agents =
            Agents.create log ~session ~project:dir ~toolchain:(Toolchain.inherited ()) ~hub ~skills ~studio ~sight:(fun _ -> Lwt.return_none)
              ~outlines:(fun () -> []) ~person:dir
              ~arranged:(Lwt.return { Agents.layouts; person = Person_id "owner"; first = "Agents" })
          in
          let rec until ~seconds probe =
            Option.fold ~some:Lwt.return_some
              ~none:(match seconds > 0. with true -> Lwt.bind (Lwt_unix.sleep 0.02) (fun () -> until ~seconds:(seconds -. 0.02) probe) | false -> Lwt.return_none)
              (probe ())
          in
          match Agents.start agents ~context:[] words with
          | Error problem -> Test.fail_reportf "refused: %s" (Yojson.Safe.to_string (Protocol.problem_to_json problem))
          | Ok goal -> (
              let asked =
                let received = List.fold_left Filename.concat dir [ ".teaide"; "replay"; "received.jsonl" ] in
                let turns = match stop with On_first -> 1 | On_second _ -> 2 in
                until ~seconds:5. (fun () ->
                    match In_channel.with_open_bin received In_channel.input_lines with
                    | lines when List.length lines >= turns -> Some ()
                    | _ | (exception Sys_error _) -> None)
              in
              match Lwt_main.run asked with
              | None -> Test.fail_report "the arranger never asked the model"
              | Some () -> (
                  let stopped_at = Log.last log in
                  match Agents.stop_goal agents goal with
                  | Error _ -> Test.fail_report "the goal was not running when it was stopped"
                  | Ok () -> (
                      let ending =
                        Lwt_main.run
                          (until ~seconds:5. (fun () ->
                               List.find_map
                                 (fun (event : Protocol.event) -> match event.body with Goal_ended { goal = ended; ending } when ended = goal -> Some ending | _ -> None)
                                 (Log.since log 0)))
                      in
                      let ticks_after =
                        List.filter (fun (event : Protocol.event) -> match event.body with Budget_tick _ -> true | _ -> false) (Log.since log stopped_at)
                      in
                      match (ending, ticks_after) with
                      | None, _ -> Test.fail_report "the goal did not end within 5 s of the stop"
                      | Some Stopped, [] -> true
                      | Some Stopped, _ :: _ -> Test.fail_reportf "%d tokens ticks came after the stop" (List.length ticks_after)
                      | Some other, _ -> Test.fail_reportf "the goal ended as %s" (Yojson.Safe.to_string (Protocol.goal_ending_to_json other))))));
    ]
