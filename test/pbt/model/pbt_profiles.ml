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
      Test.make ~name:"a chat moved to another project keeps its model there, its own choice or the default it followed, with no trust asked"
        ~count:(Pbt.count 40)
        Gen.(quad (int_range 0 2) (int_range 0 2) (option (int_range 0 2)) (option (int_range 0 2)))
        (fun (first, second, own, there) ->
          let from = Filename.temp_dir "teaide-pbt-carry-from-" "" and into = Filename.temp_dir "teaide-pbt-carry-into-" "" in
          let script = "recorded-" ^ Filename.basename from ^ ".json" in
          Out_channel.with_open_bin (Filename.concat from script) (fun output -> output_string output "{}");
          Out_channel.with_open_bin (Filename.concat into "there.json") (fun output -> output_string output "{}");
          let models = [| Replay_model { script }; Claude_model { model = "claude-opus-5-5" }; Codex_model { model = "gpt-6.2-astra"; effort = "high" } |] in
          let session = Thread_session { conversation = Conversation_id ("c" ^ string_of_int first) } in
          let configured project choice =
            match Model.settings_command ~project (Model_configure { choice; key = None }) with Some (Model_configured _) -> true | _ -> false
          in
          let chosen project = Result.fold ~ok:Model.chosen ~error:(fun _ -> "refused") (Model.read_for ~project (Some session)) in
          let () = Result.get_ok (Trust.grant ~project:from) in
          let set_up =
            configured from models.(second) && configured from models.(first)
            && Option.fold ~none:true
                 ~some:(fun pick ->
                   match Model.settings_command ~project:from (Chat_model { session; choice = Some models.(pick) }) with
                   | Some (Chat_model_changed _) -> true
                   | _ -> pick <> first && pick <> second)
                 own
            && Option.fold ~none:true ~some:(fun _ -> configured into (Replay_model { script = "there.json" })) there
          in
          let before = chosen from in
          set_up && before <> "refused" && Model.carry ~from ~into session = Ok () && chosen into = before
          && (match Trust.standing ~project:into with Untrusted _ -> true | Trusted -> false));
      Test.make ~name:"a chat moved on its project's default follows the new project's when it changes, and one with its own model keeps it"
        ~count:(Pbt.count 40)
        Gen.(quad (int_range 0 1) (int_range 0 1) (option (int_range 0 1)) (int_range 1 3))
        (fun (default, later, own, moves) ->
          let models = [| Claude_model { model = "claude-opus-5-5" }; Codex_model { model = "gpt-6.2-astra"; effort = "high" } |] in
          let session = Thread_session { conversation = Conversation_id "c1" } in
          let folder () = Filename.temp_dir "teaide-pbt-follow-" "" in
          let configured project choice = ignore (Model.settings_command ~project (Model_configure { choice; key = None })) in
          let kept project =
            match Model.settings_command ~project (Model_settings { session = Some session }) with Some (Model_settings_read { choice; _ }) -> choice | _ -> None
          in
          let from = folder () in
          Array.iter (configured from) models;
          configured from models.(default);
          Option.iter (fun pick -> ignore (Model.settings_command ~project:from (Chat_model { session; choice = Some models.(pick) }))) own;
          let last =
            List.fold_left
              (fun from _ ->
                let into = folder () in
                Result.get_ok (Model.carry ~from ~into session);
                into)
              from (List.init moves Fun.id)
          in
          let expected = Option.fold ~none:models.(default) ~some:(Array.get models) own in
          let arrived = kept last = Some expected in
          configured last models.(later);
          arrived && kept last = Some (Option.fold ~none:models.(later) ~some:(Array.get models) own));
      Test.make ~name:"saving the model settings keeps a trusted project trusted, so the next turn asks nothing" ~count:(Pbt.count 20)
        Gen.(oneof_list [ Claude_model { model = "claude-sonnet-5-5" }; Codex_model { model = "gpt-6.2-astra"; effort = "medium" } ])
        (fun choice ->
          let project = Filename.temp_dir "teaide-pbt-rewrite-" "" in
          let () = Result.get_ok (Trust.grant ~project) in
          match Model.settings_command ~project (Model_configure { choice; key = None }) with
          | Some (Model_configured _) -> (match (Trust.standing ~project, Model.read ~project) with Trusted, Ok _ -> true | _ -> false)
          | _ -> false);
      Test.make ~name:"the replay finds a recording by its words in any case and order, and misses words it never heard" ~count:(Pbt.count 120)
        Gen.(
          pair
            (shuffle_list [ ("открой", "ОТКРОЙ"); ("проект", "Проект"); ("sqlgg", "SQLGG"); ("ёлка", "Ёлка"); ("now", "Now") ])
            (pair (list_size (int_range 5 5) bool) (int_range 1 5)))
        (fun (words, (upper, kept)) ->
          let project = Filename.temp_dir "teaide-pbt-replay-words-" "" in
          let words = List.filteri (fun index _ -> index < kept) words in
          let recorded = String.concat " " (List.map fst (List.rev words)) in
          let asked = String.concat " " (List.mapi (fun index (low, high) -> if List.nth upper index then high else low) words) in
          let missed = asked ^ " zzz" |> String.split_on_char ' ' |> List.tl |> String.concat " " in
          Sys.mkdir (Filename.concat project ".teaide") 0o755;
          Out_channel.with_open_bin (Filename.concat project "script.json") (fun output ->
              output_string output (Yojson.Safe.to_string (`Assoc [ ("goals", `List [ `Assoc [ ("goal", `String recorded); ("planner", `List [ `Assoc [ ("reply", `String "found it") ] ]) ] ]) ])));
          Out_channel.with_open_bin (List.fold_left Filename.concat project [ ".teaide"; "model.json" ]) (fun output ->
              output_string output (Yojson.Safe.to_string (`Assoc [ ("provider", `String "replay"); ("script", `String "script.json") ])));
          let model = Result.get_ok (Model.read ~project) in
          let planned goal = Lwt_main.run (Model.turn model ~cue:(Planning { goal }) ~limit:Model.longest ~system:"s" [ { Llm.role = User; parts = [ Text goal ] } ]) in
          (match planned asked with Ok ({ reply; _ } : Model.answer) -> reply.text = "found it" | Error _ -> false)
          && match planned missed with Error (`Model (Replay_unmatched _)) -> true | Ok _ | Error _ -> false);
      Test.make ~name:"a Claude step model cannot replace the configured Codex model" ~count:(Pbt.count 20)
        Gen.(oneof_list [ "gpt-6-luna"; "gpt-6.2-sol"; "gpt-6.2-astra" ])
        (fun chosen ->
          let project = Filename.temp_dir "teaide-pbt-codex-" "" in
          let choice = Codex_model { model = chosen; effort = "medium" } in
          match Model.settings_command ~project (Model_configure { choice; key = None }) with
          | Some (Model_configured _) ->
              let () = Result.get_ok (Trust.grant ~project) in
              let model = Result.get_ok (Model.read ~project) in
              Model.chosen (Model.named model "claude-sonnet-5-5") = chosen
              && Model.chosen (Model.named model "gpt-6-custom") = "gpt-6-custom"
          | _ -> false);
      (let word = Gen.(string_size ~gen:(char_range 'a' 'z') (int_range 1 10)) in
       let source =
         Gen.(
           oneof
             [
               map3 (fun brand model key -> (Brand_model { brand; model }, Some ("sk-" ^ key))) (oneof_list all_of_model_brand) word word;
               map2 (fun model key -> (Anthropic_model { model }, Some ("sk-ant-" ^ key))) word word;
               map (fun model -> (Openai_model { base_url = "http://localhost:11434/v1"; model }, None)) word;
               map2 (fun program args -> (Command_model { command = program; args }, None)) word (list_size (int_range 0 3) word);
               map (fun model -> (Claude_model { model }, None)) word;
             ])
       in
       Test.make ~name:"each source of the settings reads back as saved, one profile of each, and a brand's key is kept for that brand alone"
         ~count:(Pbt.count 40)
         Gen.(list_size (int_range 1 6) source)
         (fun saved ->
           List.iter (fun brand -> Unix.putenv (Model_brand.variable brand) "") all_of_model_brand;
           let project = Filename.temp_dir "teaide-pbt-sources-" "" in
           let () = Result.get_ok (Trust.grant ~project) in
           let answers = List.filter_map (fun (choice, key) -> match Model.settings_command ~project (Model_configure { choice; key }) with Some (Model_configured { settings; _ }) -> Some settings | _ -> None) saved in
           let expected = List.fold_left (fun kept (choice, _) -> choice :: List.filter (fun old -> not (Model_file.equal_source (Model_file.source old) (Model_file.source choice))) kept) [] saved in
           let keyed = List.filter (fun brand -> List.exists (function Brand_model { brand = saved; _ }, _ -> equal_model_brand saved brand | _ -> false) saved) all_of_model_brand in
           match (List.rev answers, List.rev saved) with
           | settings :: _, (last, _) :: _ ->
               List.length answers = List.length saved
               && settings.default_choice = Some last && settings.profiles = expected
               && List.equal equal_model_brand settings.keyed keyed
               && (match last with
                  | Brand_model { brand; model } -> Result.fold ~ok:Model.name ~error:(fun _ -> "") (Model.read ~project) = model ^ " at " ^ Model_brand.base_url brand
                  | Anthropic_model _ | Openai_model _ | Command_model _ | Claude_model _ | Codex_model _ | Replay_model _ -> true)
           | _ -> false));
      Test.make ~name:"a release build never offers Replay, and a development build offers every source" ~count:(Pbt.count 50)
        Gen.(
          oneof
            [
              map (fun script -> Replay_model { script }) (string_size ~gen:(char_range 'a' 'z') (int_range 1 8));
              map (fun brand -> Brand_model { brand; model = "m" }) (oneof_list all_of_model_brand);
              return (Command_model { command = "ollama"; args = [ "run"; "qwen3-coder" ] });
              return (Codex_model { model = "gpt-6.2-astra"; effort = "high" });
            ])
        (fun choice ->
          match (choice, Model_file.offered Build.Release choice, Model_file.offered Build.current choice) with
          | Replay_model _, Error _, Ok developed -> developed = choice
          | Replay_model _, Ok _, _ -> false
          | (Brand_model _ | Command_model _ | Codex_model _ | Claude_model _ | Anthropic_model _ | Openai_model _), Ok released, Ok developed -> released = choice && developed = choice
          | _, _, Error _ | _, Error _, _ -> false);
      Test.make ~name:"a release build reads a model file that names Replay as no model chosen, and keeps every other file as written"
        ~count:(Pbt.count 100)
        Gen.(
          pair
            (option (oneof [ oneof_list [ "codex"; "claude"; "anthropic"; "openai"; "command"; "replay" ]; string_size ~gen:(char_range 'a' 'z') (int_range 1 8) ]))
            (option (string_size ~gen:(char_range 'a' 'z') (int_range 1 8))))
        (fun (provider, script) ->
          let file = { Model_file.empty with provider; script } in
          match (Model_file.said file, Model_file.in_build Build.Release file, Model_file.in_build Build.current file) with
          | Some (Known Replay), None, Some developed -> developed = file
          | Some (Known Replay), Some _, _ -> false
          | (Some (Known (Codex | Claude | Anthropic | Openai | Command)) | Some (Unknown _) | None), Some released, Some developed -> released = file && developed = file
          | _, None, _ | _, _, None -> false);
    ]
