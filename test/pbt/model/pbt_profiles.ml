open Protocol
open QCheck2

let () =
  let config = Filename.temp_dir "teaide-pbt-model-config-" "" in
  Unix.putenv "TEAIDE_CONFIG" config;
  Pbt.run
    [
      Test.make ~name:"changing a project default leaves each chat's choice intact until it follows the default again" ~count:(Pbt.count 35)
        Gen.(pair (int_range 1 50) (int_range 51 100))
        (fun (first, second) ->
          let project = Filename.temp_dir "teaide-pbt-model-" "" in
          let a = "first-" ^ string_of_int first ^ ".json" in
          let b = "second-" ^ string_of_int second ^ ".json" in
          List.iter
            (fun file -> Out_channel.with_open_bin (Filename.concat project file) (fun output -> output_string output "{}"))
            [ a; b ];
          let settings command =
            match Model.settings_command ~project command with Some reply -> reply | None -> failwith "the settings command did not reply"
          in
          let first = Replay_model { script = a } and second = Replay_model { script = b } in
          let original = Goal_session { goal = Goal_id "g1" } and other = Thread_session { conversation = Conversation_id "c1" } in
          let chose session =
            match settings (Model_settings { session = Some session }) with Model_settings_read { choice; _ } -> choice | _ -> failwith "settings did not load"
          in
          let selected session =
            Result.fold ~ok:(fun model -> Model.chosen model) ~error:(fun _ -> "") (Model.read_for ~project (Some session))
          in
          match settings (Model_configure { choice = first; key = None }) with
          | Model_configured _ ->
              (match settings (Chat_model { session = original; choice = Some first }) with
              | Chat_model_changed _ ->
                  (match settings (Model_configure { choice = second; key = None }) with
                  | Model_configured _ ->
                      let stayed = chose original = Some first && selected original = "replay " ^ a in
                      let followed = chose other = None && selected other = "replay " ^ b in
                      (match settings (Chat_model { session = original; choice = None }) with
                      | Chat_model_changed _ -> stayed && followed && chose original = None && selected original = "replay " ^ b
                      | _ -> false)
                  | _ -> false)
              | _ -> false)
          | _ -> false);
    ]
