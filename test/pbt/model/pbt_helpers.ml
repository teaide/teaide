open Protocol
open QCheck2

type setup = Configured of configured_model * string option | Program of string

let () =
  let config = Filename.temp_dir "teaide-pbt-helpers-config-" "" in
  Unix.putenv "TEAIDE_CONFIG" config;
  let word = Gen.(string_size ~gen:(char_range 'a' 'z') (int_range 1 12)) in
  let setup =
    Gen.(
      oneof
        [
          map2 (fun model effort -> Configured (Codex_model { model = "gpt-" ^ model; effort }, None)) word (oneof_list [ "medium"; "high"; "xhigh" ]);
          map (fun model -> Configured (Claude_model { model = "claude-" ^ model }, None)) word;
          map2 (fun model key -> Configured (Anthropic_model { model = "claude-" ^ model }, Some ("sk-ant-" ^ key))) word word;
          map (fun model -> Configured (Openai_model { base_url = "http://localhost:11434/v1"; model }, None)) word;
          map3 (fun brand model key -> Configured (Brand_model { brand; model }, Some ("sk-" ^ key))) (oneof_list all_of_model_brand) word word;
          map (fun program -> Configured (Command_model { command = program; args = [] }, None)) (oneof_list [ "cat"; "ollama" ]);
          return (Configured (Replay_model { script = "recorded.json" }, None));
          map (fun program -> Program program) (oneof_list [ "cat"; "codex"; "ollama" ]);
        ])
  in
  let print = function
    | Configured (choice, _) -> Yojson.Basic.to_string (configured_model_to_json choice)
    | Program program -> "the command " ^ program
  in
  let read setup =
    let project = Filename.temp_dir "teaide-pbt-helpers-" "" in
    Out_channel.with_open_bin (Filename.concat project "recorded.json") (fun output -> output_string output "{}");
    (match setup with
    | Configured (choice, key) -> (
        match Model.settings_command ~project (Model_configure { choice; key }) with
        | Some (Model_configured _) -> ()
        | Some _ | None -> Test.fail_reportf "%s was not configured" (print setup))
    | Program program ->
        let file = List.fold_left Filename.concat project [ ".teaide"; "model.json" ] in
        (match Sys.mkdir (Filename.dirname file) 0o755 with () -> () | exception Sys_error _ -> ());
        Out_channel.with_open_bin file (fun output ->
            output_string output (Yojson.Basic.to_string (Model_file.to_json { Model_file.empty with provider = Some "command"; command = Some program; args = Some [] }))));
    Result.get_ok (Trust.grant ~project);
    match Model.read ~project with Ok model -> model | Error _ -> Test.fail_reportf "%s did not load" (print setup)
  in
  let on_plan = function
    | Configured ((Codex_model _ | Claude_model _ | Command_model _), _) | Program _ -> `Plan
    | Configured ((Anthropic_model _ | Brand_model _ | Openai_model _ | Replay_model _), _) -> `Key
  in
  let own = function
    | Configured ((Codex_model _ | Claude_model _), _) -> `Own
    | Configured ((Command_model _ | Anthropic_model _ | Brand_model _ | Openai_model _ | Replay_model _), _) | Program _ -> `Not_own
  in
  Pbt.run
    [
      Test.make ~name:"a goal's work goes to the person's own Claude Code or Codex in every build, and to a helper otherwise"
        ~count:(Pbt.count 25) ~print setup (fun setup ->
          let model = read setup in
          match (own setup, on_plan setup, Model.worker Build.Release model, Model.worker Build.current model) with
          | `Own, _, Ok (Own released), Ok (Own developed) ->
              Some released.runtime = Model.runtime model && Some developed.runtime = Model.runtime model
              && Model.name (Model.working (Own released)) = Model.name model
          | `Not_own, `Plan, Error (`Model Helpers_need_key), Ok (Helped _) -> true
          | `Not_own, `Key, Ok (Helped _), Ok (Helped _) -> true
          | _, _, (Ok (Own _ | Helped _) | Error (`Model _)), (Ok (Own _ | Helped _) | Error (`Model _)) ->
              Test.fail_reportf "%s went to the wrong worker" (print setup));
      Test.make ~name:"in a release build a plan login never satisfies a helper, and a key always does" ~count:(Pbt.count 25) ~print setup (fun setup ->
          match (on_plan setup, Model.helper Build.Release (read setup)) with
          | `Plan, Error (`Model Helpers_need_key) -> true
          | `Key, Ok helper -> Model.name (Model.helping helper) = Model.name (read setup)
          | `Plan, Ok _ -> Test.fail_reportf "%s ran TeaIDE's helper on a plan login in a release build" (print setup)
          | (`Plan | `Key), Error (`Model refused) -> Test.fail_reportf "%s refused as %s" (print setup) (Yojson.Basic.to_string (model_setup_to_json refused)));
      Test.make ~name:"in a development build every model, a plan login too, satisfies a helper" ~count:(Pbt.count 25) ~print setup (fun setup ->
          let model = read setup in
          Result.fold ~ok:(fun helper -> Model.name (Model.helping helper) = Model.name model) ~error:(fun _ -> false) (Model.helper Build.current model));
      Test.make ~name:"in a development build a helper's turn runs on a program on the person's login" ~count:(Pbt.count 10) word (fun said ->
          match
            Lwt_main.run (Model.turn (read (Program "cat")) ~cue:(Critiquing { subject = said }) ~limit:Model.longest ~system:"the system" [ { Llm.role = User; parts = [ Text said ] } ])
          with
          | Ok answer -> String.ends_with ~suffix:said (String.trim answer.reply.text)
          | Error (`Model fault) -> Test.fail_reportf "the turn failed: %s" (Yojson.Basic.to_string (model_fault_to_json fault)));
    ]
