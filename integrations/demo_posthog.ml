let tools (world : World.Posthog.t) =
  let flags = ref (List.map (fun (flag : World.Posthog.flag) -> (flag, 1)) world.flags) in
  let failure code id text = { Tool.code; id; text } in
  let contains text word =
    let text = String.lowercase_ascii text and word = String.lowercase_ascii word in
    let n = String.length word in
    let rec at i = i + n <= String.length text && (String.sub text i n = word || at (i + 1)) in
    at 0
  in
  let summary (id, name, description, updated, shape) =
    `Assoc
      [
        ("id", `Int id);
        ("short_id", `String (Printf.sprintf "tx%06d" id));
        ("name", `String name);
        ("description", `String description);
        ("favorited", `Bool false);
        ("last_modified_at", `String updated);
        ("tags", `List []);
        ( "query",
          `Assoc
            [
              ("kind", `String "InsightVizNode");
              ("source", `Assoc [ ("kind", `String (match shape with World.Posthog.Funnel _ -> "FunnelsQuery" | World.Posthog.Trend _ -> "TrendsQuery")) ]);
            ] );
      ]
  in
  let insight arguments =
    let wanted = Yojson.Safe.Util.member "insightId" arguments in
    Option.to_result
      ~none:(failure "unknown_insight" (Yojson.Safe.to_basic wanted) "No such insight")
      (List.find_opt
         (fun (id, _, _, _, _) -> match wanted with `Int n -> n = id | `String s -> s = string_of_int id || s = Printf.sprintf "tx%06d" id | _ -> false)
         world.insights)
  in
  let flag_json ((flag : World.Posthog.flag), version) =
    `Assoc
      [
        ("id", `Int flag.id);
        ("key", `String flag.key);
        ("name", `String flag.name);
        ("active", `Bool (flag.active = `Active));
        ("filters", `Assoc [ ("groups", `List [ `Assoc [ ("properties", `List []); ("rollout_percentage", `Int flag.rollout); ("variant", `Null) ] ]) ]);
        ("tags", `List (List.map (fun tag -> `String tag) flag.tags));
        ("version", `Int version);
        ("deleted", `Bool false);
        ("status", `String (if flag.active = `Active then "ACTIVE" else "INACTIVE"));
      ]
  in
  let changed arguments change =
    Result.bind (By_fields.given_number arguments "id") (fun id ->
        Result.bind
          (Option.to_result ~none:(Tool.unknown "feature_flag" (`Int id)) (List.find_opt (fun ((flag : World.Posthog.flag), _) -> flag.id = id) !flags))
          (fun (flag, version) ->
            match Yojson.Safe.Util.member "version" arguments with
            | `Int given when given <> version -> Error (failure "version_conflict" (`Int id) "The flag changed since it was read (409): read it again")
            | _ ->
                Result.map
                  (fun next ->
                    let entry = (next, if next = flag then version else version + 1) in
                    flags := List.map (fun (((other : World.Posthog.flag), _) as kept) -> if other.id = id then entry else kept) !flags;
                    flag_json entry)
                  (change flag)))
  in
  let identified = [ By_fields.required "id" `Integer "The flag's numeric ID"; By_fields.optional "version" `Integer "The version of the flag as it was read" ] in
  [
    {
      By_fields.name = "projects-get";
      about = "Fetches projects that the user has access to in the current organization.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("results", `List [ `Assoc [ ("id", `Int 1); ("name", `String world.project) ] ]) ]));
    };
    {
      name = "insights-list";
      about = "List saved insights in the project: metadata only, not the query results.";
      access = Tool.Reads;
      fields = [ By_fields.optional "search" `String "Part of the name or description"; By_fields.optional "limit" `Integer "How many to return" ];
      run =
        (fun arguments ->
          let search = Option.value ~default:"" (By_fields.text arguments "search") in
          let kept = List.filter (fun (_, name, description, _, _) -> contains (name ^ " " ^ description) search) world.insights in
          Ok
            (`Assoc
               [
                 ("count", `Int (List.length kept));
                 ("next", `Null);
                 ("previous", `Null);
                 ("results", `List (List.filteri (fun i _ -> i < By_fields.number arguments "limit" ~default:100) (List.map summary kept)));
               ]));
    };
    {
      name = "insight-get";
      about = "A saved insight by its numeric id or short_id: metadata and query definition, not the results.";
      access = Tool.Reads;
      fields = [ By_fields.required "insightId" `String "The insight's numeric id or 8-character short_id" ];
      run = (fun arguments -> Result.map summary (insight arguments));
    };
    {
      name = "insight-query";
      about = "Execute a saved insight's query and return its results.";
      access = Tool.Reads;
      fields =
        [
          By_fields.required "insightId" `String "The insight to run: its numeric id or short_id";
          By_fields.optional "output_format" (`Choice [ "optimized"; "json" ]) "optimized or json";
        ];
      run =
        (fun arguments ->
          Result.map
            (fun ((_, name, _, _, shape) as found) ->
              `Assoc
                [
                  ("insight", summary found);
                  ( "results",
                    match shape with
                    | World.Posthog.Funnel steps ->
                        `List
                          (List.mapi
                             (fun order (step, count) ->
                               `Assoc [ ("action_id", `String step); ("name", `String step); ("order", `Int order); ("count", `Int count); ("type", `String "events") ])
                             steps)
                    | Trend { start = hour, minute; step; values } ->
                        let labels =
                          List.mapi
                            (fun i _ ->
                              let at = (hour * 60) + minute + (i * step) in
                              `String (Printf.sprintf "%02d:%02d" (at / 60 mod 24) (at mod 60)))
                            values
                        in
                        `List
                          [
                            `Assoc
                              [
                                ("label", `String name);
                                ("count", `Float (List.fold_left ( +. ) 0. values));
                                ("data", `List (List.map (fun value -> `Float value) values));
                                ("labels", `List labels);
                                ("days", `List labels);
                              ];
                          ] );
                ])
            (insight arguments));
    };
    {
      name = "feature-flag-get-all";
      about = "Feature flags in the current project, with a search by key or name.";
      access = Tool.Reads;
      fields = [ By_fields.optional "search" `String "Part of the key or name"; By_fields.optional "limit" `Integer "How many to return" ];
      run =
        (fun arguments ->
          let search = Option.value ~default:"" (By_fields.text arguments "search") in
          let kept = List.filter (fun ((flag : World.Posthog.flag), _) -> contains (flag.key ^ " " ^ flag.name) search) !flags in
          Ok (`Assoc [ ("count", `Int (List.length kept)); ("next", `Null); ("previous", `Null); ("results", `List (List.map flag_json kept)) ]));
    };
    {
      name = "feature-flag-enable";
      about = "Turn a feature flag on: sets active to true and changes nothing else.";
      access = Tool.Changes;
      fields = identified;
      run = (fun arguments -> changed arguments (fun flag -> Ok { flag with active = `Active }));
    };
    {
      name = "feature-flag-disable";
      about = "Turn a feature flag off: sets active to false and changes nothing else.";
      access = Tool.Changes;
      fields = identified;
      run = (fun arguments -> changed arguments (fun flag -> Ok { flag with active = `Inactive }));
    };
    {
      name = "feature-flag-set-release-condition-rollout";
      about = "Set what percentage of one release condition's audience a feature flag is served to.";
      access = Tool.Changes;
      fields =
        identified
        @ [ By_fields.required "condition_index" `Integer "Which release condition, from 0"; By_fields.required "rollout_percentage" `Integer "0 to 100" ];
      run =
        (fun arguments ->
          Result.bind (By_fields.given_number arguments "rollout_percentage") (fun percent ->
              if percent < 0 || percent > 100 then Error (failure "out_of_range" (`Int percent) "rollout_percentage must be between 0 and 100")
              else changed arguments (fun flag -> Ok { flag with rollout = percent })));
    };
  ]
