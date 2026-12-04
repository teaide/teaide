open QCheck2

let cues =
  [
    Model.Planning { goal = "add a test for Dialect.of_string" };
    Planning { goal = "make me a widget with the game 2048" };
    Doing { goal = "add a test for Dialect.of_string"; part = "Write test/test_dialect.ml"; round = 0 };
    Doing { goal = "add a test for Dialect.of_string"; part = "Write test/test_dialect.ml"; round = 1 };
    Doing { goal = "add a test for Dialect.of_string"; part = "Run the whole suite"; round = 0 };
    Widget { wish = "make me a widget with the game 2048" };
    Asking { question = "what does Dream.router do?" };
    Arranging { words = "a layout for review" };
    Critiquing { subject = "the widget Game2048, round 0" };
  ]

let project script =
  let folder = Filename.temp_dir "teaide-pbt-tape" "" in
  Sys.mkdir (Filename.concat folder ".teaide") 0o755;
  Out_channel.with_open_bin (List.fold_left Filename.concat folder [ ".teaide"; "model.json" ]) (fun channel ->
      Out_channel.output_string channel (Yojson.Safe.to_string (`Assoc [ ("provider", `String "replay"); ("script", `String script) ])));
  folder

let history turn =
  List.concat (List.init turn (fun _ -> [ { Llm.role = User; parts = [ Text "go on" ] }; { Llm.role = Assistant; parts = [ Text "a reply" ] } ])) @ [ { Llm.role = User; parts = [ Text "the task" ] } ]

let reply = Gen.(map (String.concat "") (list_size (int_range 1 12) (oneof_list [ "a"; "b"; " "; "\n"; "```elm"; "ж"; "\""; "\\"; "{}" ])))
let usage = Gen.(map (fun (input, output, cached, written) -> { Llm.input; output; cached; written }) (quad (int_range 0 90000) (int_range 0 9000) (int_range 0 5000) (int_range 0 5000)))

let session =
  Gen.(
    map
      (fun picks -> List.map (fun (cue, recorded) -> (List.nth cues cue, recorded)) picks)
      (list_size (int_range 1 24) (pair (int_range 0 (List.length cues - 1)) (pair reply usage))))

let numbered session =
  List.rev
    (snd
       (List.fold_left
          (fun (seen, done_) (cue, recorded) ->
            let turn = Option.value ~default:0 (List.assoc_opt cue seen) in
            ((cue, turn + 1) :: List.remove_assoc cue seen, (cue, turn, recorded) :: done_))
          ([], []) session))

let replayed model (cue, turn) = Lwt_main.run (Model.turn model ~cue ~limit:Model.longest ~system:"the system" (history turn))

let () =
  Unix.putenv "TEAIDE_CONFIG" (Filename.temp_dir "teaide-pbt-tape-config" "");
  Pbt.run
    [
      Test.make ~name:"tape: a recording replays every turn it heard, by the cue and the turn, with its usage" ~count:(Pbt.count 60) session (fun session ->
          let turns = numbered session in
          let source =
            let folder = Filename.temp_dir "teaide-pbt-source" "" in
            let script = Filename.concat folder "source.json" in
            let listed cue =
              `List
                (List.filter_map
                   (fun (heard, _, ((text : string), (spent : Llm.usage))) ->
                     match heard = cue with
                     | true ->
                         Some
                           (`Assoc
                             [
                               ("reply", `String text);
                               ("input", `Int spent.input);
                               ("output", `Int spent.output);
                               ("cached", `Int spent.cached);
                               ("written", `Int spent.written);
                             ])
                     | false -> None)
                   turns)
            in
            let goal text =
              `Assoc
                [
                  ("goal", `String text);
                  ("planner", listed (Model.Planning { goal = text }));
                  ( "parts",
                    `List
                      (List.filter_map
                         (function
                           | Model.Doing { goal; part; round = 0 } when goal = text ->
                               Some
                                 (`Assoc
                                   [
                                     ("part", `String part);
                                     ("turns", listed (Model.Doing { goal; part; round = 0 }));
                                     ("again", listed (Model.Doing { goal; part; round = 1 }));
                                   ])
                           | _ -> None)
                         cues) );
                ]
            in
            Out_channel.with_open_bin script (fun channel ->
                Out_channel.output_string channel
                  (Yojson.Safe.to_string
                     (`Assoc
                       [
                         ("goals", `List [ goal "add a test for Dialect.of_string"; goal "make me a widget with the game 2048" ]);
                         ("widgets", `List [ `Assoc [ ("widget", `String "make me a widget with the game 2048"); ("turns", listed (Model.Widget { wish = "make me a widget with the game 2048" })) ] ]);
                         ("questions", `List [ `Assoc [ ("question", `String "what does Dream.router do?"); ("turns", listed (Model.Asking { question = "what does Dream.router do?" })) ] ]);
                         ("arrangements", `List [ `Assoc [ ("words", `String "a layout for review"); ("turns", listed (Model.Arranging { words = "a layout for review" })) ] ]);
                         ( "critiques",
                           `List [ `Assoc [ ("subject", `String "the widget Game2048, round 0"); ("turns", listed (Model.Critiquing { subject = "the widget Game2048, round 0" })) ] ] );
                       ])));
            script
          in
          let tape = Filename.concat (Filename.temp_dir "teaide-pbt-tape-out" "") "tape.json" in
          Unix.putenv "TEAIDE_RECORD" tape;
          let heard = Result.get_ok (Model.read ~project:(project source)) in
          Unix.putenv "TEAIDE_RECORD" "";
          let first = List.map (fun (cue, turn, _) -> replayed heard (cue, turn)) turns in
          let again = Result.get_ok (Model.read ~project:(project tape)) in
          let second = List.map (fun (cue, turn, _) -> replayed again (cue, turn)) turns in
          List.for_all2
            (fun (_, _, (text, spent)) (live, replay) ->
              match (live, replay) with
              | Ok ({ reply = live; _ } : Model.answer), Ok ({ reply = replay; _ } : Model.answer) ->
                  live.text = text && replay.text = text && live.usage = spent && replay.usage = spent
              | _ -> false)
            turns (List.combine first second));
      Test.make ~name:"tape: a turn heard again replaces the one it heard before, and nothing else" ~count:(Pbt.count 60)
        Gen.(pair (pair reply usage) (pair reply usage))
        (fun ((first, spent), (second, spent_again)) ->
          let folder = Filename.temp_dir "teaide-pbt-again" "" in
          let script = Filename.concat folder "source.json" in
          let planner text spent = `Assoc [ ("reply", `String text); ("input", `Int spent.Llm.input); ("output", `Int spent.output); ("cached", `Int spent.cached); ("written", `Int spent.written) ] in
          let write turns =
            Out_channel.with_open_bin script (fun channel ->
                Out_channel.output_string channel (Yojson.Safe.to_string (`Assoc [ ("goals", `List [ `Assoc [ ("goal", `String "g"); ("planner", `List turns) ] ]) ])))
          in
          let tape = Filename.concat folder "tape.json" in
          let cue = Model.Planning { goal = "g" } in
          let heard turns =
            write turns;
            Unix.putenv "TEAIDE_RECORD" tape;
            let model = Result.get_ok (Model.read ~project:(project script)) in
            Unix.putenv "TEAIDE_RECORD" "";
            model
          in
          ignore (replayed (heard [ planner first spent; planner "second turn" spent ]) (cue, 0));
          ignore (replayed (heard [ planner first spent; planner "second turn" spent ]) (cue, 1));
          ignore (replayed (heard [ planner second spent_again ]) (cue, 0));
          let replay = Result.get_ok (Model.read ~project:(project tape)) in
          match (replayed replay (cue, 0), replayed replay (cue, 1)) with
          | Ok { reply = again; _ }, Ok { reply = kept; _ } -> again.text = second && again.usage = spent_again && kept.text = "second turn"
          | _ -> false);
    ]
