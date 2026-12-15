open QCheck2

let folder = Filename.temp_dir "teaide-pbt-tuning" ""

let guidance =
  Gen.(
    oneof
      [
        pure Tuning.Stock_guidance;
        map
          (fun (name, text) ->
            let file = Filename.concat folder (name ^ ".md") in
            Out_channel.with_open_bin file (fun channel -> Out_channel.output_string channel text);
            Tuning.Guidance_from { file; text })
          (pair (oneof_list [ "one-agent"; "terse"; "routing-first" ]) Pbt.utf8);
      ])

let word = Gen.(oneof_list [ "dashboard"; "board"; "lint"; "схема"; "zzq"; "deploy" ])

let hints =
  Gen.(
    oneof
      [
        pure Route.Stock;
        pure Route.Planner_only;
        map (fun (workspace, project) -> Route.Widened { workspace; project }) (pair (list_size (int_range 0 3) word) (list_size (int_range 0 3) word));
      ])

let model = Gen.(option (oneof_list [ "claude-opus-5-5"; "claude-sonnet"; "claude-haiku" ]))
let critic = Gen.(oneof [ pure Tuning.Maker_model; pure Tuning.No_critic; map (fun name -> Tuning.Critic_named name) (oneof_list [ "claude-haiku-5-5"; "claude-sonnet" ]) ])

let tuning =
  Gen.(
    map
      (fun ((guidance, hints), (attempts, fixes), ((rules, skills, map), (widget, layer, agent)), ((planner, part, maker, arranger), critic)) ->
        {
          Tuning.guidance;
          hints;
          effort = Option.get (Tuning.Effort.make ~attempts ~fixes);
          caps = Option.get (Tuning.Caps.make ~rules ~skills ~map);
          space = Option.get (Tuning.Space.make ~widget ~layer ~agent);
          steps = { planner; part; maker; arranger; critic };
        })
      (quad (pair guidance hints) (pair (int_range 1 4) (int_range 0 2)) (pair (triple (int_range 0 65536) (int_range 0 65536) (int_range 0 9000)) (triple (int_range 1024 (1 lsl 30)) (int_range 1024 (1 lsl 30)) (int_range (1 lsl 20) (1 lsl 32)))) (pair (quad model model model model) critic)))

let said json = Result.get_ok (Derived.Foreign.read Tuning.Knobs.of_json (Foreign json))
let written tuning = Tuning.Knobs.to_json (Tuning.knobs tuning)

let sentence = Gen.(map (String.concat " ") (list_size (int_range 0 6) (oneof_list [ "please"; "a"; "for"; "me"; "quickly"; "the"; "сделай"; "нужен"; "make"; "widget"; "test"; "fix"; "layout"; "src/a.ml" ])))

let () =
  Pbt.run
    [
      Test.make ~name:"tuning: what [json] writes, [overlaid] reads back" ~count:(Pbt.count 200) tuning (fun tuning ->
          Tuning.overlaid Tuning.stock (Tuning.knobs tuning) = tuning && Tuning.overlaid Tuning.stock (said (written tuning)) = tuning);
      Test.make ~name:"tuning: a knob it cannot read keeps the value below it" ~count:(Pbt.count 200)
        Gen.(pair tuning (oneof_list [ `Assoc []; `Assoc [ ("maker_attempts", `Int 0) ]; `Assoc [ ("maker_fixes", `Int (-1)) ]; `Assoc [ ("rules_cap", `Int (-5)) ]; `Assoc [ ("map_tokens", `Int (-1)) ]; `Assoc [ ("widget_space", `Int 0) ]; `Assoc [ ("layer_space", `Int 100) ]; `Assoc [ ("agent_space", `Int 1023) ]; `Assoc [ ("agent_space", `Int (1024 * 1024 - 1)) ]; `Assoc [ ("hints", `String "loud") ]; `Assoc [ ("planner", `String "relative.md") ]; `Assoc [ ("planner", `String "/no/such/file.md") ] ]))
        (fun (tuning, unreadable) -> Tuning.overlaid tuning (said unreadable) = tuning);
      Test.make ~name:"tuning: a step a variant leaves out keeps its model; stock, the planner and maker run on Sonnet, the arranger and critic on Haiku, parts on the goal's model" ~count:(Pbt.count 200)
        Gen.(pair tuning (oneof_list [ "planner"; "part"; "maker"; "arranger"; "critic" ]))
        (fun (tuning, left) ->
          let json = match written tuning with `Assoc fields -> fields | _ -> [] in
          let steps = match List.assoc_opt "steps" json with Some (`Assoc steps) -> steps | _ -> [] in
          let without = `Assoc [ ("steps", `Assoc (List.filter (fun (key, _) -> key <> left) steps)) ] in
          Tuning.overlaid tuning (said without) = tuning
          && Tuning.stock.steps.maker = Some "claude-sonnet-5-5"
          && Tuning.stock.steps.planner = Some "claude-sonnet-5-5"
          && Tuning.stock.steps.arranger = Some "claude-haiku-5-5"
          && Tuning.stock.steps.part = None
          && Tuning.stock.steps.critic = Critic_named "claude-haiku-5-5"
          && (Tuning.overlaid Tuning.stock (said (`Assoc [ ("steps", `Assoc [ ("critic", `String "none") ]) ]))).steps.critic = No_critic);
      Test.make
        ~name:"tuning: the maker's effort takes at least one attempt and no negative fixes, with no cap on programs"
        ~count:(Pbt.count 300)
        Gen.(pair (int_range (-3) 9) (int_range (-3) 5))
        (fun (attempts, fixes) ->
          match Tuning.Effort.make ~attempts ~fixes with
          | Some effort -> attempts >= 1 && fixes >= 0 && effort.attempts = attempts && effort.fixes = fixes
          | None -> attempts < 1 || fixes < 0);
      Test.make ~name:"routing: with the planner only, every goal is the planner's to place" ~count:(Pbt.count 300) sentence (fun text ->
          Route.hinted Planner_only text = Unclear);
      Test.make ~name:"routing: widened by no words, the hints route as the stock ones" ~count:(Pbt.count 300) sentence (fun text ->
          Route.hinted (Widened { workspace = []; project = [] }) text = Route.hinted Stock text);
      Test.make ~name:"routing: a word added for the TeaIDE makes a goal of plain words a widget; added for the project, the project's" ~count:(Pbt.count 300)
        Gen.(pair (list_size (int_range 0 4) (oneof_list [ "please"; "a"; "for"; "me"; "quickly"; "the"; "нужен" ])) (oneof_list [ "zzqboard"; "граф" ]))
        (fun (filler, added) ->
          let text = String.concat " " (filler @ [ added ]) in
          Route.hinted (Widened { workspace = [ added ]; project = [] }) text = Workspace { place = Personal; surface = Widget }
          && Route.hinted (Widened { workspace = []; project = [ added ] }) text = Project
          && Route.hinted Stock text = Unclear);
      Test.make ~name:"routing: the hint set reads back from its JSON" ~count:(Pbt.count 200) hints (fun hints ->
          Route.hints_of_json (Route.hints_to_json hints) = hints);
    ]
