let tools (world : World.Launchdarkly.t) =
  let flags = ref world.flags in
  let now () =
    let t = Unix.gmtime (Unix.time ()) in
    Printf.sprintf "%04d-%02d-%02dT%02d:%02d:%02dZ" (t.tm_year + 1900) (t.tm_mon + 1) t.tm_mday t.tm_hour t.tm_min t.tm_sec
  in
  let failure code id text = { Tool.code; id = `String id; text } in
  let project arguments =
    Result.bind (By_fields.given arguments "projectKey") (fun key -> if key = world.project then Ok () else Error (Tool.unknown "project" (`String key)))
  in
  let environment arguments =
    Result.bind (By_fields.given arguments "env") (fun wanted ->
        Option.to_result ~none:(Tool.unknown "environment" (`String wanted))
          (List.find_map
             (fun (key, name) -> if key = wanted || String.lowercase_ascii name = String.lowercase_ascii wanted then Some key else None)
             world.environments))
  in
  let found arguments =
    Result.bind (By_fields.given arguments "flagKey") (fun key ->
        Option.to_result ~none:(Tool.unknown "flag" (`String key)) (List.find_opt (fun (flag : World.Launchdarkly.flag) -> flag.key = key) !flags))
  in
  let serving (flag : World.Launchdarkly.flag) env = Option.to_result ~none:(Tool.unknown "environment" (`String env)) (List.assoc_opt env flag.environments) in
  let summary (flag : World.Launchdarkly.flag) (served : World.Launchdarkly.serving) =
    [
      ("key", `String flag.key);
      ("name", `String flag.name);
      ("kind", `String "boolean");
      ("tags", `List (List.map (fun tag -> `String tag) flag.tags));
      ("temporary", `Bool true);
      ("archived", `Bool false);
      ("deprecated", `Bool false);
      ("maintainer", `Assoc [ ("name", `String flag.maintainer) ]);
      ("on", `Bool (served.state = `On));
    ]
  in
  let detailed (flag : World.Launchdarkly.flag) env (served : World.Launchdarkly.serving) =
    `Assoc
      (summary flag served
      @ [
          ("description", `String flag.description);
          ("environmentKey", `String env);
          ("lastModified", `String served.updated);
          ( "variations",
            `List
              [
                `Assoc [ ("_id", `String (flag.key ^ "-true")); ("value", `Bool true); ("name", `String "On") ];
                `Assoc [ ("_id", `String (flag.key ^ "-false")); ("value", `Bool false); ("name", `String "Off") ];
              ] );
          ("offVariation", `Int 1);
          ( "fallthrough",
            if served.rollout >= 100 then `Assoc [ ("variation", `Int 0) ]
            else if served.rollout <= 0 then `Assoc [ ("variation", `Int 1) ]
            else
              `Assoc
                [
                  ( "rollout",
                    `Assoc
                      [
                        ("contextKind", `String "user");
                        ( "variations",
                          `List
                            [
                              `Assoc [ ("variation", `Int 0); ("weight", `Int (served.rollout * 1000)) ];
                              `Assoc [ ("variation", `Int 1); ("weight", `Int ((100 - served.rollout) * 1000)) ];
                            ] );
                      ] );
                ] );
          ( "rules",
            `List
              (List.mapi
                 (fun i (rule : World.Launchdarkly.rule) ->
                   `Assoc
                     [
                       ("_id", `String (Printf.sprintf "%s-rule-%d" flag.key (i + 1)));
                       ("description", `String rule.description);
                       ("variation", `Int 0);
                       ( "clauses",
                         `List
                           [
                             `Assoc
                               [
                                 ("_id", `String (Printf.sprintf "%s-clause-%d" flag.key (i + 1)));
                                 ("contextKind", `String "user");
                                 ("attribute", `String rule.attribute);
                                 ("op", `String rule.op);
                                 ("values", `List (List.map (fun value -> `String value) rule.values));
                                 ("negate", `Bool false);
                               ];
                           ] );
                     ])
                 served.rules) );
          ( "targets",
            match served.targets with
            | [] -> `List []
            | keys -> `List [ `Assoc [ ("variation", `Int 0); ("contextKind", `String "user"); ("values", `List (List.map (fun key -> `String key) keys)) ] ] );
          ("prerequisites", `List []);
        ])
  in
  let changed arguments change =
    Result.bind (project arguments) (fun () ->
        Result.bind (environment arguments) (fun env ->
            Result.bind (found arguments) (fun flag ->
                Result.bind (serving flag env) (fun served ->
                    Result.map
                      (fun (served : World.Launchdarkly.serving) ->
                        let served = { served with updated = now () } in
                        let flag = { flag with environments = List.map (fun (key, other) -> (key, if key = env then served else other)) flag.environments } in
                        flags := List.map (fun (other : World.Launchdarkly.flag) -> if other.key = flag.key then flag else other) !flags;
                        detailed flag env served)
                      (change served)))))
  in
  let scope =
    [ By_fields.required "projectKey" `String "The project key"; By_fields.required "flagKey" `String "The flag key"; By_fields.required "env" `String "The environment key, e.g. production" ]
  in
  [
    {
      By_fields.name = "get-projects";
      about = "Without projectKey: list projects. With projectKey: one project and its environments.";
      access = Tool.Reads;
      fields = [ By_fields.optional "projectKey" `String "The project key"; By_fields.optional "query" `String "Searches name or key" ];
      run =
        (fun arguments ->
          match By_fields.text arguments "projectKey" with
          | None ->
              Ok
                (`Assoc
                   [
                     ("items", `List [ `Assoc [ ("key", `String world.project); ("name", `String world.title); ("tags", `List []) ] ]);
                     ("totalCount", `Int 1);
                     ("hasMore", `Bool false);
                   ])
          | Some _ ->
              Result.map
                (fun () ->
                  `Assoc
                    [
                      ("key", `String world.project);
                      ("name", `String world.title);
                      ( "environments",
                        `List (List.mapi (fun i (key, name) -> `Assoc [ ("key", `String key); ("name", `String name); ("critical", `Bool (i = 0)) ]) world.environments) );
                      ("environmentTotalCount", `Int (List.length world.environments));
                      ("hasMore", `Bool false);
                    ])
                (project arguments));
    };
    {
      name = "get-flags";
      about = "Without flagKey: a summary per flag in one environment. With flagKey: one flag in env with its targeting tree and variations.";
      access = Tool.Reads;
      fields =
        [
          By_fields.required "projectKey" `String "The project key";
          By_fields.required "env" `String "The environment key, e.g. production";
          By_fields.optional "flagKey" `String "One flag, with its full targeting";
          By_fields.optional "query" `String "Searches flag names and keys";
          By_fields.optional "includeDescription" `Boolean "Also return each flag's description";
          By_fields.optional "offset" `Integer "Where the page starts";
        ];
      run =
        (fun arguments ->
          Result.bind (project arguments) (fun () ->
              Result.bind (environment arguments) (fun env ->
                  match By_fields.text arguments "flagKey" with
                  | Some _ -> Result.bind (found arguments) (fun flag -> Result.map (detailed flag env) (serving flag env))
                  | None ->
                      let query = String.lowercase_ascii (Option.value ~default:"" (By_fields.text arguments "query")) in
                      let has text =
                        let text = String.lowercase_ascii text and n = String.length query in
                        let rec at i = i + n <= String.length text && (String.sub text i n = query || at (i + 1)) in
                        at 0
                      in
                      let described = By_fields.flag arguments "includeDescription" ~set:`Described ~unset:`Brief in
                      Ok
                        (`Assoc
                           [
                             ( "items",
                               `List
                                 (List.filter_map
                                    (fun (flag : World.Launchdarkly.flag) ->
                                      if has flag.key || has flag.name then
                                        Result.to_option
                                          (Result.map
                                             (fun served ->
                                               `Assoc (summary flag served @ match described with `Described -> [ ("description", `String flag.description) ] | `Brief -> []))
                                             (serving flag env))
                                      else None)
                                    !flags) );
                             ("environmentKey", `String env);
                             ("totalCount", `Int (List.length !flags));
                             ("hasMore", `Bool false);
                           ]))));
    };
    {
      name = "get-flag-status-across-envs";
      about = "Whether a flag is still evaluated, and where: its lifecycle status per environment.";
      access = Tool.Reads;
      fields =
        [
          By_fields.required "projectKey" `String "The project key";
          By_fields.required "flagKey" `String "The flag key";
          By_fields.optional "allEnvs" `Boolean "Every environment, not only the critical ones";
        ];
      run =
        (fun arguments ->
          Result.bind (project arguments) (fun () ->
              Result.map
                (fun (flag : World.Launchdarkly.flag) ->
                  `Assoc
                    [
                      ("exists", `Bool true);
                      ("key", `String flag.key);
                      ( "environments",
                        `Assoc
                          (List.map
                             (fun (env, (served : World.Launchdarkly.serving)) ->
                               ( env,
                                 `Assoc
                                   [
                                     ("name", `String (match served.state with `Off -> "inactive" | `On when served.rollout >= 100 -> "launched" | `On -> "active"));
                                     ("lastRequested", `String served.updated);
                                     ("on", `Bool (served.state = `On));
                                   ] ))
                             flag.environments) );
                    ])
                (found arguments)));
    };
    {
      name = "toggle-flag";
      about = "Turn a feature flag's targeting on or off in a specific environment.";
      access = Tool.Changes;
      fields = scope @ [ By_fields.required "on" `Boolean "True turns targeting on, false turns it off" ];
      run =
        (fun arguments ->
          match Yojson.Safe.Util.member "on" arguments with
          | `Bool _ | `String ("true" | "false") -> changed arguments (fun served -> Ok { served with state = By_fields.flag arguments "on" ~set:`On ~unset:`Off })
          | _ -> Error (failure "missing_argument" "on" "Missing argument on"));
    };
    {
      name = "update-rollout";
      about = "Change a flag's default rule to a percentage rollout or a single variation in one environment.";
      access = Tool.Changes;
      fields =
        scope
        @ [
            By_fields.optional "variationIndex" `Integer "Serve this one variation to everyone";
            By_fields.optional "weights" `Objects "A percentage rollout: [{variationIndex, percent}], summing to 100";
          ];
      run =
        (fun arguments ->
          let open Yojson.Safe.Util in
          let percent =
            match (member "weights" arguments, to_int_option (member "variationIndex" arguments)) with
            | `List weights, _ ->
                let share index =
                  List.fold_left
                    (fun sum weight ->
                      if to_int_option (member "variationIndex" weight) = Some index then sum + Option.value ~default:0 (to_int_option (member "percent" weight)) else sum)
                    0 weights
                in
                if share 0 + share 1 = 100 then Ok (share 0) else Error (failure "invalid_weights" (string_of_int (share 0 + share 1)) "The weights must sum to 100")
            | _, Some 0 -> Ok 100
            | _, Some 1 -> Ok 0
            | _, Some other -> Error (failure "unknown_variation" (string_of_int other) "A boolean flag has variations 0 and 1")
            | _, None -> Error (failure "missing_argument" "weights" "Pass weights or variationIndex")
          in
          Result.bind percent (fun rollout -> changed arguments (fun served -> Ok { served with rollout })));
    };
  ]
