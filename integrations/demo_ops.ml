let series ~start:(hour, minute) ~step values =
  `List
    (List.mapi
       (fun i value ->
         let at = (hour * 60) + minute + (i * step) in
         `Assoc [ ("time", `String (Printf.sprintf "%02d:%02d" (at / 60 mod 24) (at mod 60))); ("value", `Float value) ])
       values)

let clock () =
  let now = Unix.localtime (Unix.time ()) in
  Printf.sprintf "%02d:%02d" now.tm_hour now.tm_min

let mentions text word =
  let text = String.lowercase_ascii text and word = String.lowercase_ascii word in
  let n = String.length word in
  let rec at i = i + n <= String.length text && (String.sub text i n = word || at (i + 1)) in
  at 0

let gitlab { World.Gitlab.repository; merge_requests; pipelines } =
  let pipelines = ref pipelines in
  let pipeline (id, branch, status, stage, duration, author, created) =
    `Assoc
      [
        ("id", `Int id);
        ("ref", `String branch);
        ("status", `String status);
        ("stage", `String stage);
        ("duration", `Int duration);
        ("author", `String author);
        ("created", `String created);
      ]
  in
  [
    {
      Tool.name = "list_merge_requests";
      about = "Merge requests in the " ^ repository ^ " repository.";
      access = Tool.Reads;
      fields = [ Tool.optional "state" `String "opened, merged or all" ];
      run =
        (fun arguments ->
          let state = Option.value ~default:"all" (Tool.text arguments "state") in
          Ok
            (`Assoc
               [
                 ( "merge_requests",
                   `List
                     (List.map
                        (fun (iid, title, author, st, branch, issue) ->
                              `Assoc
                                [
                                  ("iid", `Int iid);
                                  ("title", `String title);
                                  ("author", `String author);
                                  ("state", `String st);
                                  ("source_branch", `String branch);
                                  ( "pipeline",
                                    `String
                                      (Option.fold ~none:"none"
                                         ~some:(fun (_, _, status, _, _, _, _) -> status)
                                         (List.find_opt (fun (_, b, _, _, _, _, _) -> b = branch) !pipelines)) );
                                  ("issue", `String issue);
                                ])
                        (List.filter (fun (_, _, _, st, _, _) -> state = "all" || state = st) merge_requests)) );
               ]));
    };
    {
      name = "list_pipelines";
      about = repository ^ " pipelines, newest first.";
      access = Tool.Reads;
      fields = [ Tool.optional "ref" `String "Branch, e.g. main" ];
      run =
        (fun arguments ->
          let keeps (_, branch, _, _, _, _, _) = Option.fold ~none:true ~some:(fun wanted -> wanted = branch) (Tool.text arguments "ref") in
          Ok (`Assoc [ ("pipelines", `List (List.map pipeline (List.filter keeps !pipelines))) ]));
    };
    {
      name = "retry_pipeline";
      about = "Retry the failed and canceled jobs of a pipeline.";
      access = Tool.Changes;
      fields = [ Tool.required "pipeline_id" `Integer "Pipeline id" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given_number arguments "pipeline_id") (fun id ->
              Option.to_result ~none:(Tool.unknown "pipeline" (`Int id))
                (Option.map
                   (fun (i, branch, _, stage, _, author, _) ->
                     let retried = (i, branch, "running", stage, 0, author, clock ()) in
                     pipelines := List.map (fun ((i', _, _, _, _, _, _) as p) -> if i' = id then retried else p) !pipelines;
                     pipeline retried)
                   (List.find_opt (fun (i, _, _, _, _, _, _) -> i = id) !pipelines))));
    };
  ]

let vercel (world : World.Vercel.t) =
  let open World.Vercel in
  let team = world.team in
  let epoch stamp =
    Scanf.sscanf stamp "%d-%d-%dT%d:%d" (fun year month day hour minute ->
        let year = if month <= 2 then year - 1 else year in
        let era = year / 400 in
        let within = year - (era * 400) in
        let shifted = (month + 9) mod 12 in
        let of_year = ((153 * shifted) + 2) / 5 + day - 1 in
        let of_era = (within * 365) + (within / 4) - (within / 100) + of_year in
        let days = (era * 146097) + of_era - 719468 in
        ((days * 1440) + (hour * 60) + minute) * 60_000)
  in
  let now () = int_of_float (Unix.gettimeofday () *. 1000.) in
  let deployments = ref world.deployments in
  let stamps = Hashtbl.of_seq (List.to_seq (List.map (fun d -> (d.id, epoch d.created)) world.deployments)) in
  let failures = ref world.failures in
  let settling = Hashtbl.create 4 in
  let pointers = Hashtbl.create 2 in
  let envs = Hashtbl.of_seq (List.to_seq (List.map (fun p -> (p.name, p.envs)) world.projects)) in
  let made = ref 0 in
  let stamp d = Option.value ~default:0 (Hashtbl.find_opt stamps d.id) in
  let state d =
    Option.fold ~none:d.state ~some:(fun (at, final) -> if now () < at then Building else final) (Hashtbl.find_opt settling d.id)
  in
  let state_name d = match state d with Queued -> "QUEUED" | Building -> "BUILDING" | Ready -> "READY" | Error -> "ERROR" | Canceled -> "CANCELED" in
  let target_name target = match target with Production -> "production" | Preview -> "preview" in
  let url d = String.concat "-" [ d.project; String.lowercase_ascii (String.sub d.id 4 (String.length d.id - 4)); team.slug ] ^ ".vercel.app" in
  let username d = String.lowercase_ascii d.author in
  let current p =
    Option.fold
      ~none:
        (List.find_opt (fun d -> d.project = p.name && d.target = Production && state d = Ready)
           (List.sort (fun a b -> compare (stamp b) (stamp a)) !deployments))
      ~some:(fun id -> List.find_opt (fun d -> d.id = id) !deployments)
      (Hashtbl.find_opt pointers p.name)
  in
  let project_of d = List.find_opt (fun p -> p.name = d.project) world.projects in
  let serving d =
    Option.fold ~none:[]
      ~some:(fun p ->
        if Option.map (fun c -> c.id) (current p) = Some d.id then
          List.filter_map (fun domain -> match domain.serves with Production_domain -> Some (`String domain.domain) | Branch _ | Redirect _ -> None) p.domains
        else [])
      (project_of d)
  in
  let meta d =
    let org, repo = Option.fold ~none:(team.slug, d.project) ~some:(fun p -> match String.split_on_char '/' p.repo with [ org; repo ] -> (org, repo) | _ -> (team.slug, p.repo)) (project_of d) in
    `Assoc
      [
        ("githubCommitRef", `String d.branch);
        ("githubCommitSha", `String d.sha);
        ("githubCommitMessage", `String d.message);
        ("githubCommitAuthorName", `String d.author);
        ("githubCommitOrg", `String org);
        ("githubCommitRepo", `String repo);
      ]
  in
  let timing d =
    let created = stamp d in
    [ ("buildingAt", `Int (created + 4000)) ]
    @ match state d with Ready | Error | Canceled -> [ ("ready", `Int (created + 4000 + (d.seconds * 1000))) ] | Queued | Building -> []
  in
  let summary_fields d =
      [
         ("uid", `String d.id);
         ("name", `String d.project);
         ("url", `String (url d));
         ("created", `Int (stamp d));
         ("createdAt", `Int (stamp d));
         ("state", `String (state_name d));
         ("readyState", `String (state_name d));
         ("type", `String "LAMBDAS");
         ("target", match d.target with Production -> `String "production" | Preview -> `Null);
         ("projectId", `String (Option.fold ~none:"" ~some:(fun p -> p.project_id) (project_of d)));
         ("creator", `Assoc [ ("uid", `String ("usr_" ^ username d)); ("username", `String (username d)) ]);
         ("meta", meta d);
         ("inspectorUrl", `String (String.concat "/" [ "https://vercel.com"; team.slug; d.project; String.sub d.id 4 (String.length d.id - 4) ]));
       ]
      @ timing d
  in
  let summary d = `Assoc (summary_fields d) in
  let failure_of d = List.find_opt (fun f -> f.failed = d.id) !failures in
  let detail d =
    `Assoc
      ((("id", `String d.id) :: List.filter (fun (key, _) -> key <> "uid" && key <> "state" && key <> "created") (summary_fields d))
      @ [ ("alias", `List (serving d)); ("aliasAssigned", `Bool (serving d <> [])) ]
      @
      match (state d, failure_of d) with
      | Error, Some f -> [ ("errorCode", `String "BUILD_FAILED"); ("errorMessage", `String (List.nth f.log (List.length f.log - 1))) ]
      | _ -> [])
  in
  let project_json p =
    let latest = List.filteri (fun i _ -> i < 3) (List.filter (fun d -> d.project = p.name) !deployments) in
    let org, repo = match String.split_on_char '/' p.repo with [ org; repo ] -> (org, repo) | _ -> (team.slug, p.repo) in
    `Assoc
      [
        ("id", `String p.project_id);
        ("name", `String p.name);
        ("accountId", `String team.team_id);
        ("framework", `String p.framework);
        ("updatedAt", `Int (epoch p.updated));
        ("link", `Assoc [ ("type", `String "github"); ("org", `String org); ("repo", `String repo); ("productionBranch", `String "main") ]);
        ("latestDeployments", `List (List.map summary latest));
        ("targets", `Assoc (Option.fold ~none:[] ~some:(fun d -> [ ("production", detail d) ]) (current p)));
      ]
  in
  let teamed arguments =
    Option.fold ~none:(Ok team)
      ~some:(fun given -> if given = team.team_id || given = team.slug then Ok team else Error (Tool.unknown "team" (`String given)))
      (Tool.text arguments "teamId")
  in
  let project_named wanted =
    Option.to_result ~none:(Tool.unknown "project" (`String wanted)) (List.find_opt (fun p -> p.project_id = wanted || p.name = wanted) world.projects)
  in
  let project arguments key = Result.bind (teamed arguments) (fun _ -> Result.bind (Tool.given arguments key) project_named) in
  let deployment arguments key =
    Result.bind (teamed arguments) (fun _ ->
        Result.bind (Tool.given arguments key) (fun wanted ->
            Option.to_result ~none:(Tool.unknown "deployment" (`String wanted))
              (List.find_opt (fun d -> d.id = wanted || url d = wanted || "https://" ^ url d = wanted) !deployments)))
  in
  let env_json p env =
    let kind = match env.secrecy with Sensitive -> "sensitive" | Encrypted -> "encrypted" | Plain -> "plain" in
    `Assoc
      ([
         ("id", `String ("env_" ^ String.concat "" (String.split_on_char '_' (String.lowercase_ascii env.key))));
         ("key", `String env.key);
         ("type", `String kind);
         ("target", `List (List.map (fun target -> `String (target_name target)) env.targets));
         ("configurationId", `Null);
         ("createdAt", `Int (epoch env.updated));
         ("updatedAt", `Int (epoch env.updated));
         ("projectId", `String p.project_id);
       ]
      @ match env.secrecy with Plain -> [ ("value", `String env.value) ] | Encrypted | Sensitive -> [])
  in
  let body arguments = match Yojson.Safe.Util.member "requestBody" arguments with `Assoc _ as body -> body | _ -> `Assoc [] in
  let targets_of json =
    match Yojson.Safe.Util.member "target" json with
    | `List names -> List.filter_map (fun name -> match name with `String "production" -> Some Production | `String "preview" -> Some Preview | _ -> None) names
    | `String "production" -> [ Production ]
    | `String "preview" -> [ Preview ]
    | _ -> []
  in
  let log_lines d =
    let start =
      [
        ("command", "Cloning github.com/" ^ Option.fold ~none:d.project ~some:(fun p -> p.repo) (project_of d) ^ " (Branch: " ^ d.branch ^ ", Commit: " ^ d.sha ^ ")");
        ("stdout", "Running \"vercel build\"");
        ("stdout", "Installing dependencies...");
        ("command", "Running \"npm run build\"");
      ]
    in
    let rest =
      match (state d, failure_of d) with
      | Error, Some f ->
          List.map
            (fun line ->
              ( (if List.exists (fun prefix -> String.starts_with ~prefix line) [ "Error"; "❌"; "Type error"; "Failed"; "    at"; "./"; "src/" ] then "stderr" else "stdout"),
                line ))
            f.log
      | Error, None -> [ ("stderr", "Error: Command \"npm run build\" exited with 1") ]
      | Building, _ | Queued, _ -> [ ("stdout", "Creating an optimized production build ...") ]
      | Canceled, _ -> [ ("stdout", "Build canceled by " ^ username d) ]
      | Ready, _ ->
          [
            ("stdout", Printf.sprintf "Compiled successfully in %ds" (max 1 (d.seconds - 12)));
            ("stdout", "Collecting page data ...");
            ("stdout", "Deploying outputs...");
            ("stdout", "Deployment completed");
          ]
    in
    List.mapi (fun i (kind, text) -> `Assoc [ ("created", `Int (stamp d + 4000 + (i * 900))); ("type", `String kind); ("text", `String text) ]) (start @ rest)
  in
  let redeploy source target =
    incr made;
    let fresh =
      {
        source with
        id = Printf.sprintf "dpl_%dRd%s" !made (String.sub source.id 4 3);
        state = Building;
        target;
        author = "You";
        created = source.created;
        seconds = max 20 source.seconds;
      }
    in
    let ready_in =
      match (List.find_opt (fun f -> f.failed = source.id) !failures, project_of source) with
      | Some { cause = Missing_env key; _ }, Some p
        when List.exists (fun env -> env.key = key && List.mem target env.targets) (Option.value ~default:[] (Hashtbl.find_opt envs p.name)) ->
          Ready
      | Some f, _ ->
          failures := { f with failed = fresh.id } :: !failures;
          Error
      | None, _ -> Ready
    in
    Hashtbl.replace stamps fresh.id (now ());
    Hashtbl.replace settling fresh.id (now () + 6000, ready_in);
    if target = Production then Hashtbl.remove pointers source.project;
    deployments := fresh :: !deployments;
    fresh
  in
  let point arguments way =
    Result.bind (project arguments "projectId") (fun p ->
        Result.bind (deployment arguments "deploymentId") (fun d ->
            match (d.project = p.name, state d, way, d.target) with
            | false, _, _, _ -> Error (Tool.unknown "deployment" (`String d.id))
            | true, Ready, `Promote, _ | true, Ready, `Rollback, Production ->
                Hashtbl.replace pointers p.name d.id;
                Ok (`Assoc [])
            | true, _, _, _ -> Error { Tool.code = "not_promotable"; id = `String d.id; text = "Only a ready deployment can serve production" }))
  in
  let team_field = Tool.optional "teamId" `String "Team ID or slug" in
  [
    {
      Tool.name = "list_teams";
      about = "List the teams you can access.";
      access = Tool.Reads;
      fields = [ Tool.optional "limit" `Integer "Maximum number of teams" ];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ( "teams",
                   `List
                     [
                       `Assoc
                         [
                           ("id", `String team.team_id);
                           ("slug", `String team.slug);
                           ("name", `String team.team_name);
                           ("membership", `Assoc [ ("role", `String "OWNER") ]);
                         ];
                     ] );
                 ("pagination", `Assoc [ ("count", `Int 1); ("next", `Null); ("prev", `Null) ]);
               ]));
    };
    {
      name = "list_projects";
      about = "List projects in your account or selected team.";
      access = Tool.Reads;
      fields = [ team_field; Tool.optional "search" `String "Search projects by the name field"; Tool.optional "limit" `String "Limit the number of projects returned" ];
      run =
        (fun arguments ->
          Result.map
            (fun _ ->
              let shown = List.filter (fun p -> Option.fold ~none:true ~some:(fun words -> mentions p.name words) (Tool.text arguments "search")) world.projects in
              `Assoc
                [
                  ("projects", `List (List.map project_json shown));
                  ("pagination", `Assoc [ ("count", `Int (List.length shown)); ("next", `Null); ("prev", `Null) ]);
                ])
            (teamed arguments));
    };
    {
      name = "get_project";
      about = "Get a project by ID or name, including its configuration.";
      access = Tool.Reads;
      fields = [ Tool.required "idOrName" `String "The unique project identifier or the project name"; team_field ];
      run = (fun arguments -> Result.map project_json (project arguments "idOrName"));
    };
    {
      name = "list_deployments";
      about = "List deployments, optionally filtered by project.";
      access = Tool.Reads;
      fields =
        [
          Tool.optional "projectId" `String "Filter deployments from the given ID or name";
          Tool.optional "target" `String "Filter deployments based on the environment";
          Tool.optional "state" `String "Filter deployments based on their state (BUILDING, ERROR, INITIALIZING, QUEUED, READY, CANCELED)";
          Tool.optional "branch" `String "Filter deployments based on the branch name";
          Tool.optional "limit" `Integer "Maximum number of deployments to list from a request";
          team_field;
        ];
      run =
        (fun arguments ->
          Result.bind (teamed arguments) (fun _ ->
              Result.map
                (fun within ->
                  let keeps d =
                    Option.fold ~none:true ~some:(fun p -> p.name = d.project) within
                    && Option.fold ~none:true ~some:(fun wanted -> wanted = target_name d.target) (Tool.text arguments "target")
                    && Option.fold ~none:true ~some:(fun wanted -> List.mem (state_name d) (String.split_on_char ',' wanted)) (Tool.text arguments "state")
                    && Option.fold ~none:true ~some:(fun wanted -> wanted = d.branch) (Tool.text arguments "branch")
                  in
                  let shown =
                    List.filteri
                      (fun i _ -> i < Tool.number arguments "limit" ~default:20)
                      (List.sort (fun a b -> compare (stamp b) (stamp a)) (List.filter keeps !deployments))
                  in
                  `Assoc
                    [
                      ("deployments", `List (List.map summary shown));
                      ("pagination", `Assoc [ ("count", `Int (List.length shown)); ("next", `Null); ("prev", `Null) ]);
                    ])
                (Option.fold ~none:(Ok None) ~some:(fun wanted -> Result.map Option.some (project_named wanted)) (Tool.text arguments "projectId"))));
    };
    {
      name = "get_deployment";
      about = "Get a deployment by ID or hostname.";
      access = Tool.Reads;
      fields = [ Tool.required "idOrUrl" `String "The unique identifier or hostname of the deployment"; team_field ];
      run = (fun arguments -> Result.map detail (deployment arguments "idOrUrl"));
    };
    {
      name = "get_deployment_build_logs";
      about = "Get the build logs for a deployment by ID or URL, to investigate why a build failed.";
      access = Tool.Reads;
      fields =
        [
          Tool.required "idOrUrl" `String "The unique identifier or hostname of the deployment";
          Tool.required "teamId" `String "The team ID or slug";
          Tool.optional "limit" `Integer "Maximum number of log lines to return";
          Tool.optional "errorsOnly" `Boolean "Return only error, stderr, exit, and fatal events";
        ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "teamId") (fun _ ->
              Result.map
                (fun d ->
                  let lines =
                    Tool.flag arguments "errorsOnly"
                      ~set:(List.filter (fun line -> Yojson.Safe.Util.(member "type" line) = `String "stderr") (log_lines d))
                      ~unset:(log_lines d)
                  in
                  let limit = Tool.number arguments "limit" ~default:100 in
                  `Assoc
                    [
                      ("deploymentId", `String d.id);
                      ("readyState", `String (state_name d));
                      ("logs", `List (List.filteri (fun i _ -> i >= List.length lines - limit) lines));
                    ])
                (deployment arguments "idOrUrl")));
    };
    {
      name = "list_project_domains";
      about = "Retrieve project domains by project by id or name.";
      access = Tool.Reads;
      fields = [ Tool.required "idOrName" `String "The unique project identifier or the project name"; Tool.optional "production" `String "Only production domains when true"; team_field ];
      run =
        (fun arguments ->
          Result.map
            (fun p ->
              let shown =
                List.filter
                  (fun domain -> Tool.text arguments "production" <> Some "true" || domain.serves = Production_domain)
                  p.domains
              in
              let created = epoch p.updated - (86_400_000 * 30) in
              `Assoc
                [
                  ( "domains",
                    `List
                      (List.map
                         (fun domain ->
                           let apex = match List.rev (String.split_on_char '.' domain.domain) with top :: name :: _ -> name ^ "." ^ top | _ -> domain.domain in
                           `Assoc
                             [
                               ("name", `String domain.domain);
                               ("apexName", `String apex);
                               ("projectId", `String p.project_id);
                               ("redirect", match domain.serves with Redirect target -> `String target | Production_domain | Branch _ -> `Null);
                               ("redirectStatusCode", match domain.serves with Redirect _ -> `Int 308 | Production_domain | Branch _ -> `Null);
                               ("gitBranch", match domain.serves with Branch branch -> `String branch | Production_domain | Redirect _ -> `Null);
                               ("verified", `Bool true);
                               ("createdAt", `Int created);
                               ("updatedAt", `Int created);
                             ])
                         shown) );
                  ("pagination", `Assoc [ ("count", `Int (List.length shown)); ("next", `Null); ("prev", `Null) ]);
                ])
            (project arguments "idOrName"));
    };
    {
      name = "filter_project_envs";
      about = "Retrieve the environment variables of a project by id or name.";
      access = Tool.Reads;
      fields = [ Tool.required "idOrName" `String "The unique project identifier or the project name"; Tool.optional "gitBranch" `String "Git branch of preview variables"; team_field ];
      run =
        (fun arguments ->
          Result.map
            (fun p -> `Assoc [ ("envs", `List (List.map (env_json p) (Option.value ~default:[] (Hashtbl.find_opt envs p.name)))) ])
            (project arguments "idOrName"));
    };
    {
      name = "create_project_env";
      about = "Create one or more environment variables.";
      access = Tool.Changes;
      fields =
        [
          Tool.required "idOrName" `String "The unique project identifier or the project name";
          Tool.optional "upsert" `String "Allow override of environment variable if it already exists";
          team_field;
          Tool.required "requestBody" `Object "{ key, value, type: plain | encrypted | sensitive, target: [production, preview] }";
        ];
      run =
        (fun arguments ->
          Result.bind (project arguments "idOrName") (fun p ->
              let wanted = body arguments in
              Result.bind (Tool.given wanted "key") (fun key ->
                  Result.bind (Tool.given wanted "value") (fun value ->
                      match targets_of wanted with
                      | [] -> Error { Tool.code = "missing_argument"; id = `String "target"; text = "Missing argument target" }
                      | targets ->
                          let present = Option.value ~default:[] (Hashtbl.find_opt envs p.name) in
                          let clashes env = env.key = key && List.exists (fun target -> List.mem target env.targets) targets in
                          if List.exists clashes present && Tool.text arguments "upsert" <> Some "true" then
                            Error { Tool.code = "env_exists"; id = `String key; text = "The variable already exists in that environment" }
                          else
                            let secrecy = match Tool.text wanted "type" with Some "sensitive" -> Sensitive | Some "plain" -> Plain | _ -> Encrypted in
                            let t = Unix.gmtime (Unix.time ()) in
                            let today = Printf.sprintf "%04d-%02d-%02dT%02d:%02d" (t.tm_year + 1900) (t.tm_mon + 1) t.tm_mday t.tm_hour t.tm_min in
                            let created = { key; value; targets; secrecy; updated = today } in
                            let kept =
                              List.filter_map
                                (fun env ->
                                  if env.key <> key then Some env
                                  else match List.filter (fun target -> not (List.mem target targets)) env.targets with [] -> None | rest -> Some { env with targets = rest })
                                present
                            in
                            Hashtbl.replace envs p.name (kept @ [ created ]);
                            Ok (`Assoc [ ("created", env_json p created); ("failed", `List []) ])))));
    };
    {
      name = "create_deployment";
      about = "Create a deployment from a Git source, or redeploy an existing one with requestBody.deploymentId.";
      access = Tool.Changes;
      fields =
        [
          Tool.optional "forceNew" `String "Set to 1 to bypass deployment deduplication";
          team_field;
          Tool.required "requestBody" `Object "{ name, deploymentId, target: production | preview, gitSource: { ref } }";
        ];
      run =
        (fun arguments ->
          Result.bind (teamed arguments) (fun _ ->
              let wanted = body arguments in
              let target_or source = match targets_of wanted with target :: _ -> target | [] -> source.target in
              match Tool.text wanted "deploymentId" with
              | Some id ->
                  Result.map
                    (fun source -> detail (redeploy source (target_or source)))
                    (Option.to_result ~none:(Tool.unknown "deployment" (`String id)) (List.find_opt (fun d -> d.id = id) !deployments))
              | None ->
                  Result.bind (Tool.given wanted "name") (fun name ->
                      let branch = Option.value ~default:"main" Yojson.Safe.Util.(to_string_option (member "ref" (member "gitSource" wanted))) in
                      Result.map
                        (fun source -> detail (redeploy source (target_or source)))
                        (Option.to_result ~none:(Tool.unknown "branch" (`String branch))
                           (List.find_opt (fun d -> d.project = name && d.branch = branch) (List.sort (fun a b -> compare (stamp b) (stamp a)) !deployments))))));
    };
    {
      name = "cancel_deployment";
      about = "Cancel a deployment.";
      access = Tool.Changes;
      fields = [ Tool.required "id" `String "The unique identifier of the deployment"; team_field ];
      run =
        (fun arguments ->
          Result.bind (deployment arguments "id") (fun d ->
              match state d with
              | Building | Queued ->
                  let canceled = { d with state = Canceled } in
                  Hashtbl.remove settling d.id;
                  deployments := List.map (fun other -> if other.id = d.id then canceled else other) !deployments;
                  Ok (detail canceled)
              | Ready | Error | Canceled -> Error { Tool.code = "not_cancelable"; id = `String d.id; text = "Only a queued or building deployment can be canceled" }));
    };
    {
      name = "request_promote";
      about = "Point production traffic to a given deployment.";
      access = Tool.Changes;
      fields = [ Tool.required "projectId" `String "The project ID"; Tool.required "deploymentId" `String "The deployment ID"; team_field ];
      run = (fun arguments -> point arguments `Promote);
    };
    {
      name = "request_rollback";
      about = "Point production traffic to a previous production deployment by ID.";
      access = Tool.Changes;
      fields =
        [
          Tool.required "projectId" `String "The project ID";
          Tool.required "deploymentId" `String "The ID of the deployment to rollback to";
          Tool.optional "description" `String "The reason for the rollback";
          team_field;
        ];
      run = (fun arguments -> point arguments `Rollback);
    };
  ]

let datadog { World.Datadog.monitors; statuses; metrics; logs } =
  let statuses = Hashtbl.of_seq (List.to_seq statuses) in
  let monitor (id, name, service, query, priority, triggered) =
    `Assoc
      [
        ("id", `Int id);
        ("name", `String name);
        ("status", `String (Option.value ~default:"OK" (Hashtbl.find_opt statuses id)));
        ("service", `String service);
        ("query", `String query);
        ("priority", `String priority);
        ("last_triggered", `String triggered);
      ]
  in
  [
    {
      Tool.name = "get_monitors";
      about = "Datadog monitors with their status.";
      access = Tool.Reads;
      fields = [ Tool.optional "service" `String "Service name" ];
      run =
        (fun arguments ->
          let keeps (_, _, service, _, _, _) = Option.fold ~none:true ~some:(fun wanted -> wanted = service) (Tool.text arguments "service") in
          Ok (`Assoc [ ("monitors", `List (List.map monitor (List.filter keeps monitors))) ]));
    };
    {
      name = "query_metrics";
      about = "A metric over the last two hours in 5-minute steps, picked by the words of the query: error, latency, rps and the like.";
      access = Tool.Reads;
      fields = [ Tool.optional "query" `String "For example: error rate" ];
      run =
        (fun arguments ->
          let fallback, others = metrics in
          let _, query, unit, values =
            Option.value ~default:fallback
              (Option.bind (Tool.text arguments "query") (fun asked ->
                   List.find_opt (fun (keys, _, _, _) -> List.exists (mentions asked) keys) (fallback :: others)))
          in
          Ok (`Assoc [ ("query", `String query); ("unit", `String unit); ("points", series ~start:(8, 0) ~step:5 values) ]));
    };
    {
      name = "search_logs";
      about = "Prod logs for the last hour; filter by service or substring.";
      access = Tool.Reads;
      fields = [ Tool.optional "query" `String "Service or text" ];
      run =
        (fun arguments ->
          let keeps (_, service, _, message) =
            Option.fold ~none:true ~some:(fun asked -> asked = service || mentions message asked) (Tool.text arguments "query")
          in
          Ok
            (`Assoc
               [
                 ( "logs",
                   `List
                     (List.map
                        (fun (time, service, status, message) ->
                          `Assoc [ ("time", `String time); ("service", `String service); ("status", `String status); ("message", `String message) ])
                        (List.filter keeps logs)) );
               ]));
    };
    {
      name = "mute_monitor";
      about = "Mute a monitor while we fix things.";
      access = Tool.Changes;
      fields = [ Tool.required "monitor_id" `Integer "Monitor id" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given_number arguments "monitor_id") (fun id ->
              Option.to_result ~none:(Tool.unknown "monitor" (`Int id))
                (Option.map
                   (fun found ->
                     Hashtbl.replace statuses id "Muted";
                     monitor found)
                   (List.find_opt (fun (i, _, _, _, _, _) -> i = id) monitors))));
    };
  ]

let pagerduty { World.Pagerduty.incidents; statuses; oncalls } =
  let statuses = Hashtbl.of_seq (List.to_seq statuses) in
  let status id = Option.value ~default:"triggered" (Hashtbl.find_opt statuses id) in
  let incident (id, title, service, urgency, created, assignee) =
    `Assoc
      [
        ("id", `String id);
        ("title", `String title);
        ("status", `String (status id));
        ("service", `String service);
        ("urgency", `String urgency);
        ("created", `String created);
        ("assignee", `String assignee);
      ]
  in
  let move target arguments =
    Result.bind (Tool.given arguments "incident_id") (fun id ->
        Result.bind
          (Option.to_result ~none:(Tool.unknown "incident" (`String id)) (List.find_opt (fun (i, _, _, _, _, _) -> i = id) incidents))
          (fun found ->
            match status id with
            | "resolved" -> Error { Tool.code = "already_resolved"; id = `String id; text = "Incident " ^ id ^ " is already resolved" }
            | _ ->
                Hashtbl.replace statuses id target;
                Ok (incident found)))
  in
  [
    {
      Tool.name = "list_incidents";
      about = "Incidents in the team's services, newest first.";
      access = Tool.Reads;
      fields = [ Tool.optional "status" `String "triggered, acknowledged or resolved" ];
      run =
        (fun arguments ->
          let keeps (id, _, _, _, _, _) = Option.fold ~none:true ~some:(fun wanted -> wanted = status id) (Tool.text arguments "status") in
          Ok (`Assoc [ ("incidents", `List (List.map incident (List.filter keeps incidents))) ]));
    };
    {
      name = "list_oncalls";
      about = "Who is on call now, by schedule and escalation level.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ( "oncalls",
                   `List
                     (List.map
                        (fun (schedule, level, user, start, finish) ->
                          `Assoc [ ("schedule", `String schedule); ("level", `Int level); ("user", `String user); ("start", `String start); ("end", `String finish) ])
                        oncalls) );
               ]));
    };
    {
      name = "acknowledge_incident";
      about = "Acknowledge an incident.";
      access = Tool.Changes;
      fields = [ Tool.required "incident_id" `String "Incident id" ];
      run = (fun arguments -> move "acknowledged" arguments);
    };
    {
      name = "resolve_incident";
      about = "Resolve an incident.";
      access = Tool.Changes;
      fields = [ Tool.required "incident_id" `String "Incident id" ];
      run = (fun arguments -> move "resolved" arguments);
    };
  ]

let grafana { World.Grafana.dashboards; queries; rules } =
  [
    {
      Tool.name = "search_dashboards";
      about = "Grafana dashboards; filter by a substring of the title.";
      access = Tool.Reads;
      fields = [ Tool.optional "query" `String "Part of the title" ];
      run =
        (fun arguments ->
          let keeps (_, title, _, _) = Option.fold ~none:true ~some:(mentions title) (Tool.text arguments "query") in
          Ok
            (`Assoc
               [
                 ( "dashboards",
                   `List
                     (List.map
                        (fun (uid, title, folder, tags) ->
                          `Assoc
                            [
                              ("uid", `String uid);
                              ("title", `String title);
                              ("folder", `String folder);
                              ("tags", `List (List.map (fun tag -> `String tag) tags));
                            ])
                        (List.filter keeps dashboards)) );
               ]));
    };
    {
      name = "query_prometheus";
      about = "A PromQL query over the last two hours in 10-minute steps, picked by the words of the expression.";
      access = Tool.Reads;
      fields = [ Tool.optional "expr" `String "PromQL expression" ];
      run =
        (fun arguments ->
          let fallback, others = queries in
          let _, expr, unit, values =
            Option.value ~default:fallback
              (Option.bind (Tool.text arguments "expr") (fun asked ->
                   List.find_opt (fun (keys, _, _, _) -> List.exists (mentions asked) keys) (fallback :: others)))
          in
          Ok (`Assoc [ ("expr", `String expr); ("unit", `String unit); ("points", series ~start:(8, 0) ~step:10 values) ]));
    };
    {
      name = "list_alert_rules";
      about = "Grafana alert rules and their state.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ( "rules",
                   `List
                     (List.map
                        (fun (uid, title, state, service, wait) ->
                          `Assoc [ ("uid", `String uid); ("title", `String title); ("state", `String state); ("service", `String service); ("for", `String wait) ])
                        rules) );
               ]));
    };
  ]

(** A pod the demo cluster runs for a deployment, as it stands now. *)
type pod = {
  deployment : World.Kubernetes.deployment;
  slot : int;  (** Its index among the deployment's replicas. *)
  pod_name : string;
  pod_health : World.Kubernetes.health option;
  restarts : int;
  pod_age : string;
  node : string;
  ip : string;
}

let kubernetes (world : World.Kubernetes.t) =
  let open World.Kubernetes in
  let replicas = Hashtbl.of_seq (List.to_seq (List.map (fun d -> (d.name, d.replicas)) world.deployments)) in
  let suffixes = [| "x7k2p"; "m4q9z"; "b8n3r"; "t2w6d"; "h5j1c"; "f9v4s"; "q3l8m"; "z6y2a" |] in
  let fresh = [| "c4d8f"; "w2r7k"; "j6t1n"; "p9s3v"; "g5x8b"; "y1m4h"; "k7q2z"; "d3w6s" |] in
  let replaced = Hashtbl.create 4 in
  let made = ref 0 in
  let clock = "2026-11-18T09:41:00Z" in
  let minutes age =
    Scanf.sscanf_opt age "%d%s" (fun n unit -> match unit with "s" -> 0 | "m" -> n | "h" -> n * 60 | "d" -> n * 1440 | _ -> 0) |> Option.value ~default:0
  in
  let stamp age =
    let total = (9 * 60) + 41 - minutes age in
    if total >= 0 then Printf.sprintf "2026-11-18T%02d:%02d:00Z" (total / 60) (total mod 60) else Printf.sprintf "2026-11-%02dT08:00:00Z" (max 1 (18 + (total / 1440) - 1))
  in
  let pods d =
    List.init (Option.value ~default:0 (Hashtbl.find_opt replicas d.name)) (fun i ->
        let recreated = Hashtbl.find_opt replaced (d.name, i) in
        let suffix = Option.value ~default:suffixes.(i mod Array.length suffixes) recreated in
        let health = Option.map (fun t -> t.health) (List.find_opt (fun t -> t.owner = d.name && t.index = i) world.troubles) in
        let restarts = match (recreated, health) with Some _, _ -> 0 | None, Some (Crashing { restarts; _ }) -> restarts | None, Some (Restarted n) -> n | None, None -> 0 in
        let node_index = (i + String.length d.name) mod List.length world.nodes in
        {
          deployment = d;
          slot = i;
          pod_name = String.concat "-" [ d.name; d.hash; suffix ];
          pod_health = health;
          restarts;
          pod_age = Option.fold ~none:d.age ~some:(fun _ -> "40s") recreated;
          node = List.nth world.nodes node_index;
          ip = Printf.sprintf "10.0.%d.%d" (node_index + 1) (20 + (i * 7) + String.length d.name);
        })
  in
  let all () = List.concat_map pods world.deployments in
  let status pod = match pod.pod_health with Some (Crashing { reason; _ }) -> reason | Some (Restarted _) | None -> "Running" in
  let ready pod = match pod.pod_health with Some (Crashing _) -> false | Some (Restarted _) | None -> true in
  let in_namespace arguments (d : deployment) = Option.fold ~none:true ~some:(fun wanted -> wanted = "" || wanted = d.namespace) (Tool.text arguments "namespace") in
  let labelled arguments (d : deployment) =
    Option.fold ~none:true ~some:(fun selector -> selector = "" || selector = "app=" ^ d.name || selector = "app.kubernetes.io/name=" ^ d.name) (Tool.text arguments "labelSelector")
  in
  let find arguments =
    Result.bind (Tool.given arguments "name") (fun wanted ->
        Option.to_result ~none:(Tool.unknown "pod" (`String wanted))
          (List.find_opt (fun pod -> pod.pod_name = wanted && in_namespace arguments pod.deployment) (all ())))
  in
  let named arguments =
    Result.bind (Tool.given arguments "name") (fun wanted ->
        Option.to_result ~none:(Tool.unknown "deployment" (`String wanted)) (List.find_opt (fun d -> d.name = wanted && in_namespace arguments d) world.deployments))
  in
  let app_row pod =
    `Assoc
      [
        ("Name", `String pod.pod_name);
        ("Namespace", `String pod.deployment.namespace);
        ("Status", `String "Running");
        ("Age", `String pod.pod_age);
        ("Labels", `String ("app=" ^ pod.deployment.name ^ ",pod-template-hash=" ^ pod.deployment.hash));
        ("apiVersion", `String "v1");
        ("kind", `String "Pod");
      ]
  in
  let app_columns = `List (List.map (fun c -> `String c) [ "Name"; "Namespace"; "Status"; "Age"; "Labels"; "apiVersion"; "kind" ]) in
  let pod_row pod =
    `Assoc
      [
        ("Name", `String pod.pod_name);
        ("Ready", `String (if ready pod then "1/1" else "0/1"));
        ("Status", `String (status pod));
        ("Restarts", `String (if pod.restarts = 0 then "0" else Printf.sprintf "%d (%s ago)" pod.restarts (if ready pod then "41m" else "2m")));
        ("Age", `String pod.pod_age);
        ("IP", `String pod.ip);
        ("Node", `String pod.node);
        ("Nominated Node", `String "<none>");
        ("Readiness Gates", `String "<none>");
        ("Namespace", `String pod.deployment.namespace);
      ]
  in
  let deployment_ready d = List.length (List.filter ready (pods d)) in
  let deployment_row d =
    let wanted = Option.value ~default:0 (Hashtbl.find_opt replicas d.name) in
    `Assoc
      [
        ("Name", `String d.name);
        ("Ready", `String (Printf.sprintf "%d/%d" (deployment_ready d) wanted));
        ("Up-to-date", `Int wanted);
        ("Available", `Int (deployment_ready d));
        ("Age", `String d.age);
        ("Namespace", `String d.namespace);
      ]
  in
  let deployment_object d =
    let wanted = Option.value ~default:0 (Hashtbl.find_opt replicas d.name) in
    let available = deployment_ready d in
    `Assoc
      [
        ("apiVersion", `String "apps/v1");
        ("kind", `String "Deployment");
        ( "metadata",
          `Assoc [ ("name", `String d.name); ("namespace", `String d.namespace); ("labels", `Assoc [ ("app", `String d.name) ]); ("creationTimestamp", `String (stamp d.age)); ("generation", `Int 3) ] );
        ( "spec",
          `Assoc
            [
              ("replicas", `Int wanted);
              ("selector", `Assoc [ ("matchLabels", `Assoc [ ("app", `String d.name) ]) ]);
              ("strategy", `Assoc [ ("type", `String "RollingUpdate") ]);
              ( "template",
                `Assoc
                  [
                    ("metadata", `Assoc [ ("labels", `Assoc [ ("app", `String d.name) ]) ]);
                    ("spec", `Assoc [ ("containers", `List [ `Assoc [ ("name", `String d.name); ("image", `String d.image) ] ]) ]);
                  ] );
            ] );
        ( "status",
          `Assoc
            [
              ("replicas", `Int wanted);
              ("readyReplicas", `Int available);
              ("availableReplicas", `Int available);
              ("updatedReplicas", `Int wanted);
              ( "conditions",
                `List
                  [
                    `Assoc
                      [
                        ("type", `String "Available");
                        ("status", `String (if available >= wanted then "True" else "False"));
                        ("reason", `String (if available >= wanted then "MinimumReplicasAvailable" else "MinimumReplicasUnavailable"));
                        ("message", `String (if available >= wanted then "Deployment has minimum availability." else "Deployment does not have minimum availability."));
                      ];
                  ] );
            ] );
      ]
  in
  let pod_object ({ deployment = d; pod_name = name; pod_health = health; restarts; pod_age = age; node; ip; _ } as pod) =
    let state =
      match health with
      | Some (Crashing { reason; _ }) -> `Assoc [ ("waiting", `Assoc [ ("reason", `String reason); ("message", `String ("back-off 5m0s restarting failed container=" ^ d.name ^ " pod=" ^ name)) ]) ]
      | Some (Restarted _) | None -> `Assoc [ ("running", `Assoc [ ("startedAt", `String (stamp age)) ]) ]
    in
    let last =
      match health with
      | Some (Crashing { exit_code; _ }) -> `Assoc [ ("terminated", `Assoc [ ("reason", `String "Error"); ("exitCode", `Int exit_code); ("finishedAt", `String clock) ]) ]
      | Some (Restarted _) -> `Assoc [ ("terminated", `Assoc [ ("reason", `String "OOMKilled"); ("exitCode", `Int 137); ("finishedAt", `String (stamp "41m")) ]) ]
      | None -> `Assoc []
    in
    `Assoc
      [
        ("apiVersion", `String "v1");
        ("kind", `String "Pod");
        ( "metadata",
          `Assoc
            [
              ("name", `String name);
              ("namespace", `String d.namespace);
              ("labels", `Assoc [ ("app", `String d.name); ("pod-template-hash", `String d.hash) ]);
              ("creationTimestamp", `String (stamp age));
              ("ownerReferences", `List [ `Assoc [ ("apiVersion", `String "apps/v1"); ("kind", `String "ReplicaSet"); ("name", `String (d.name ^ "-" ^ d.hash)) ] ]);
            ] );
        ("spec", `Assoc [ ("nodeName", `String node); ("containers", `List [ `Assoc [ ("name", `String d.name); ("image", `String d.image) ] ]) ]);
        ( "status",
          `Assoc
            [
              ("phase", `String "Running");
              ("podIP", `String ip);
              ("startTime", `String (stamp age));
              ( "containerStatuses",
                `List
                  [
                    `Assoc
                      [
                        ("name", `String d.name);
                        ("image", `String d.image);
                        ("ready", `Bool (ready pod));
                        ("restartCount", `Int restarts);
                        ("state", state);
                        ("lastState", last);
                      ];
                  ] );
            ] );
      ]
  in
  let resource arguments =
    Result.bind (Tool.given arguments "apiVersion") (fun api ->
        Result.map (fun kind -> (api, kind)) (Tool.given arguments "kind"))
  in
  let unsupported api kind = { Tool.code = "unsupported_resource"; id = `String (api ^ "/" ^ kind); text = "The demo cluster serves v1 Pod, v1 Namespace and apps/v1 Deployment" } in
  let namespace_field = Tool.optional "namespace" `String "Namespace" in
  let deleted pod =
    let d = pod.deployment and i = pod.slot in
    incr made;
    Hashtbl.replace replaced (d.name, i) fresh.(!made mod Array.length fresh);
    `String "Pod deleted successfully"
  in
  [
    {
      Tool.name = "namespaces_list";
      about = "List all the Kubernetes namespaces in the current cluster";
      access = Tool.Reads;
      fields = [ Tool.optional "limit" `Integer "Maximum number of items to return" ];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ("columns", app_columns);
                 ( "items",
                   `List
                     (List.map
                        (fun (name, age) ->
                          `Assoc
                            [
                              ("Name", `String name);
                              ("Status", `String "Active");
                              ("Age", `String age);
                              ("Labels", `String ("kubernetes.io/metadata.name=" ^ name));
                              ("apiVersion", `String "v1");
                              ("kind", `String "Namespace");
                            ])
                        world.namespaces) );
               ]));
    };
    {
      name = "pods_list";
      about = "List all the Kubernetes pods in the current cluster from all namespaces";
      access = Tool.Reads;
      fields = [ Tool.optional "labelSelector" `String "Kubernetes label selector (e.g. 'app=myapp')"; Tool.optional "fieldSelector" `String "Kubernetes field selector" ];
      run =
        (fun arguments ->
          Ok
            (`Assoc
               [ ("columns", app_columns); ("items", `List (List.map app_row (List.filter (fun pod -> labelled arguments pod.deployment) (all ())))) ]));
    };
    {
      name = "pods_list_in_namespace";
      about = "List all the Kubernetes pods in the specified namespace in the current cluster";
      access = Tool.Reads;
      fields = [ Tool.required "namespace" `String "Namespace to list pods from"; Tool.optional "labelSelector" `String "Kubernetes label selector" ];
      run =
        (fun arguments ->
          Result.map
            (fun _ ->
              `Assoc
                [
                  ("columns", app_columns);
                  ("items", `List (List.map app_row (List.filter (fun pod -> in_namespace arguments pod.deployment && labelled arguments pod.deployment) (all ()))));
                ])
            (Tool.given arguments "namespace"));
    };
    {
      name = "pods_get";
      about = "Get a Kubernetes Pod in the current or provided namespace with the provided name";
      access = Tool.Reads;
      fields = [ Tool.required "name" `String "Name of the Pod"; namespace_field ];
      run = (fun arguments -> Result.map pod_object (find arguments));
    };
    {
      name = "pods_log";
      about = "Get the logs of a Kubernetes Pod in the current or provided namespace with the provided name";
      access = Tool.Reads;
      fields =
        [
          Tool.required "name" `String "Name of the Pod to get the logs from";
          namespace_field;
          Tool.optional "container" `String "Name of the Pod container to get the logs from";
          Tool.optional "previous" `Boolean "Return previous terminated container logs";
          Tool.optional "tail" `Integer "Number of lines to retrieve from the end of the logs";
        ];
      run =
        (fun arguments ->
          Result.map
            (fun { deployment = d; _ } ->
              let lines = Option.value ~default:world.quiet (List.assoc_opt d.name world.logs) in
              let tail = Tool.number arguments "tail" ~default:100 in
              `String (String.concat "\n" (List.filteri (fun i _ -> i >= List.length lines - tail) lines)))
            (find arguments));
    };
    {
      name = "pods_delete";
      about = "Delete a Kubernetes Pod in the current or provided namespace with the provided name";
      access = Tool.Changes;
      fields = [ Tool.required "name" `String "Name of the Pod to delete"; namespace_field ];
      run = (fun arguments -> Result.map deleted (find arguments));
    };
    {
      name = "pods_top";
      about = "List the resource consumption (CPU and memory) as recorded by the Kubernetes Metrics Server for the specified Kubernetes Pods";
      access = Tool.Reads;
      fields = [ namespace_field; Tool.optional "all_namespaces" `Boolean "Whether to include all namespaces"; Tool.optional "name" `String "Name of the Pod" ];
      run =
        (fun arguments ->
          Ok
            (`Assoc
               [
                 ("columns", `List (List.map (fun c -> `String c) [ "Namespace"; "Name"; "CPU"; "Memory" ]));
                 ( "items",
                   `List
                     (List.map
                        (fun ({ deployment = d; slot = i; pod_name = name; _ } as pod) ->
                          let weight = String.length d.name + (i * 3) in
                          `Assoc
                            [
                              ("Namespace", `String d.namespace);
                              ("Name", `String name);
                              ("CPU", `String (if ready pod then Printf.sprintf "%dm" (weight * 7) else "1m"));
                              ("Memory", `String (if ready pod then Printf.sprintf "%dMi" (weight * 19) else "12Mi"));
                            ])
                        (List.filter
                           (fun { deployment = d; pod_name = name; _ } ->
                             (Tool.flag arguments "all_namespaces" ~set:true ~unset:(in_namespace arguments d))
                             && Option.fold ~none:true ~some:(fun wanted -> wanted = name) (Tool.text arguments "name"))
                           (all ()))) );
               ]));
    };
    {
      name = "events_list";
      about = "List all the Kubernetes events in the current cluster from all namespaces";
      access = Tool.Reads;
      fields = [ namespace_field ];
      run =
        (fun arguments ->
          let rows =
            List.filter_map
              (fun event ->
                Option.bind (List.find_opt (fun d -> d.name = event.about && in_namespace arguments d) world.deployments) (fun d ->
                    Option.map
                      (fun { pod_name = name; node; _ } ->
                        let filled =
                          List.fold_left
                            (fun text (key, value) ->
                              match String.split_on_char '{' text with
                              | [] -> text
                              | first :: rest ->
                                  first
                                  ^ String.concat ""
                                      (List.map
                                         (fun part ->
                                           if String.starts_with ~prefix:(key ^ "}") part then value ^ String.sub part (String.length key + 1) (String.length part - String.length key - 1)
                                           else "{" ^ part)
                                         rest))
                            event.message
                            [ ("pod", name); ("node", node) ]
                        in
                        `Assoc
                          [
                            ("Namespace", `String d.namespace);
                            ("Timestamp", `String (stamp event.age));
                            ("Type", `String (match event.severity with Normal -> "Normal" | Warning -> "Warning"));
                            ("Reason", `String event.reason);
                            ("InvolvedObject", `String ("Pod/" ^ name));
                            ("Message", `String (if event.count > 1 then Printf.sprintf "%s (x%d over %s)" filled event.count event.age else filled));
                          ])
                      (List.nth_opt (pods d) event.pod)))
              world.events
          in
          Ok (`Assoc [ ("columns", `List (List.map (fun c -> `String c) [ "Namespace"; "Timestamp"; "Type"; "Reason"; "InvolvedObject"; "Message" ])); ("items", `List rows) ]));
    };
    {
      name = "resources_list";
      about = "List Kubernetes resources and objects in the current cluster by providing their apiVersion and kind and optionally the namespace and label selector";
      access = Tool.Reads;
      fields =
        [
          Tool.required "apiVersion" `String "apiVersion of the resources (examples of valid apiVersion are: v1, apps/v1, networking.k8s.io/v1)";
          Tool.required "kind" `String "kind of the resources (examples of valid kind are: Pod, Service, Deployment, Ingress)";
          namespace_field;
          Tool.optional "labelSelector" `String "Optional Kubernetes label selector";
        ];
      run =
        (fun arguments ->
          Result.bind (resource arguments) (fun (api, kind) ->
              match (api, kind) with
              | "v1", "Pod" -> Ok (`List (List.map pod_row (List.filter (fun pod -> in_namespace arguments pod.deployment && labelled arguments pod.deployment) (all ()))))
              | "apps/v1", "Deployment" -> Ok (`List (List.map deployment_row (List.filter (fun d -> in_namespace arguments d && labelled arguments d) world.deployments)))
              | "v1", "Namespace" -> Ok (`List (List.map (fun (name, age) -> `Assoc [ ("Name", `String name); ("Status", `String "Active"); ("Age", `String age) ]) world.namespaces))
              | _ -> Error (unsupported api kind)));
    };
    {
      name = "resources_get";
      about = "Get a Kubernetes resource in the current cluster by providing its apiVersion, kind, optionally the namespace, and its name";
      access = Tool.Reads;
      fields = [ Tool.required "apiVersion" `String "apiVersion of the resource"; Tool.required "kind" `String "kind of the resource"; Tool.required "name" `String "Name of the resource"; namespace_field ];
      run =
        (fun arguments ->
          Result.bind (resource arguments) (fun (api, kind) ->
              match (api, kind) with
              | "v1", "Pod" -> Result.map pod_object (find arguments)
              | "apps/v1", "Deployment" -> Result.map deployment_object (named arguments)
              | _ -> Error (unsupported api kind)));
    };
    {
      name = "resources_scale";
      about = "Get or update the scale of a Kubernetes resource in the current cluster by providing its apiVersion, kind, name, and optionally the namespace";
      access = Tool.Changes;
      fields =
        [
          Tool.required "apiVersion" `String "apiVersion of the resource";
          Tool.required "kind" `String "kind of the resource";
          Tool.required "name" `String "Name of the resource";
          namespace_field;
          Tool.optional "scale" `Integer "Optional scale to update the resource's replica count to; omit it to only read the scale";
        ];
      run =
        (fun arguments ->
          Result.bind (resource arguments) (fun (api, kind) ->
              match (api, kind) with
              | "apps/v1", "Deployment" ->
                  Result.bind (named arguments) (fun d ->
                      let set =
                        match Yojson.Safe.Util.member "scale" arguments with
                        | `Null -> Ok ()
                        | _ ->
                            Result.bind (Tool.given_number arguments "scale") (fun count ->
                                if count < 0 || count > Array.length suffixes then Error { Tool.code = "out_of_range"; id = `Int count; text = "The demo cluster allows 0 to 8 replicas" }
                                else Ok (Hashtbl.replace replicas d.name count))
                      in
                      Result.map
                        (fun () ->
                          let count = Option.value ~default:0 (Hashtbl.find_opt replicas d.name) in
                          `Assoc
                            [
                              ("apiVersion", `String "autoscaling/v1");
                              ("kind", `String "Scale");
                              ("metadata", `Assoc [ ("name", `String d.name); ("namespace", `String d.namespace) ]);
                              ("spec", `Assoc [ ("replicas", `Int count) ]);
                              ("status", `Assoc [ ("replicas", `Int count); ("selector", `String ("app=" ^ d.name)) ]);
                            ])
                        set)
              | _ -> Error (unsupported api kind)));
    };
  ]

let postgres (world : World.Postgres.t) =
  let open World.Postgres in
  let tables = ref world.tables in
  let failure code id text = { Tool.code; id = `String id; text } in
  let named name = Option.to_result ~none:(failure "undefined_table" name ("relation \"" ^ name ^ "\" does not exist")) (List.find_opt (fun t -> t.table = name) !tables) in
  let tokens sql =
    let n = String.length sql in
    let rec read i acc =
      if i >= n then Ok (List.rev acc)
      else
        match sql.[i] with
        | ' ' | '\n' | '\t' | '\r' | ';' -> read (i + 1) acc
        | '\'' -> (
            match String.index_from_opt sql (i + 1) '\'' with
            | Some j -> read (j + 1) (`Text (String.sub sql (i + 1) (j - i - 1)) :: acc)
            | None -> Error (failure "syntax_error" sql "unterminated quoted string"))
        | '"' -> (
            match String.index_from_opt sql (i + 1) '"' with
            | Some j -> read (j + 1) (`Name (String.sub sql (i + 1) (j - i - 1)) :: acc)
            | None -> Error (failure "syntax_error" sql "unterminated quoted identifier"))
        | ('<' | '>' | '!') when i + 1 < n && (sql.[i + 1] = '=' || sql.[i + 1] = '>') -> read (i + 2) (`Symbol (String.sub sql i 2) :: acc)
        | (',' | '*' | '=' | '(' | ')' | '<' | '>') as c -> read (i + 1) (`Symbol (String.make 1 c) :: acc)
        | _ ->
            let j = ref i in
            while !j < n && not (String.contains " \n\t\r;,*=()<>!'\"" sql.[!j]) do
              incr j
            done;
            if !j = i then Error (failure "syntax_error" sql ("syntax error at " ^ String.make 1 sql.[i]))
            else
              let word = String.sub sql i (!j - i) in
              read !j ((match int_of_string_opt word with Some number -> `Number number | None -> `Name (String.lowercase_ascii word)) :: acc)
    in
    read 0 []
  in
  let shown value = match value with `String text -> text | `Int number -> string_of_int number | `Bool truth -> string_of_bool truth | `Null -> "" | other -> Yojson.Safe.to_string other in
  let literal token =
    match token with
    | `Text text -> Some (`String text)
    | `Number number -> Some (`Int number)
    | `Name "true" -> Some (`Bool true)
    | `Name "false" -> Some (`Bool false)
    | `Name "null" -> Some `Null
    | _ -> None
  in
  let column_of table name =
    Option.to_result
      ~none:(failure "undefined_column" name ("column \"" ^ name ^ "\" does not exist"))
      (List.find_index (fun c -> c.column = name) table.columns)
  in
  let matches pattern text =
    let pattern = String.lowercase_ascii pattern and text = String.lowercase_ascii text in
    let parts = String.split_on_char '%' pattern in
    let rec scan at parts =
      match parts with
      | [] -> true
      | [ last ] -> last = "" || (String.length text >= String.length last && String.ends_with ~suffix:last text && String.length text - String.length last >= at)
      | part :: rest -> (
          match Seq.find (fun i -> String.sub text i (String.length part) = part) (Seq.init (max 0 (String.length text - String.length part - at + 1)) (fun k -> at + k)) with
          | Some i -> scan (i + String.length part) rest
          | None -> false)
    in
    match parts with first :: _ when not (String.starts_with ~prefix:first text) -> false | _ -> scan 0 parts
  in
  let rec conditions table words =
    let rec condition column test rest =
      Result.bind (column_of table column) (fun index -> Result.map (fun (more, after) -> ((fun row -> test (List.nth row index)) :: more, after)) (continue rest))
    and continue rest = match rest with `Name "and" :: more -> conditions table more | _ -> Ok ([], rest) in
    match words with
    | `Name column :: `Name "is" :: `Name "null" :: rest -> condition column (fun value -> value = `Null) rest
    | `Name column :: `Name "is" :: `Name "not" :: `Name "null" :: rest -> condition column (fun value -> value <> `Null) rest
    | `Name column :: `Name ("like" | "ilike") :: `Text pattern :: rest -> condition column (fun value -> matches pattern (shown value)) rest
    | `Name column :: `Symbol op :: value :: rest -> (
        match literal value with
        | None -> Error (failure "syntax_error" column "expected a value after the operator")
        | Some wanted ->
            let order value = match (value, wanted) with `Int a, `Int b -> compare a b | _ -> compare (shown value) (shown wanted) in
            let test =
              match op with
              | "=" -> Some (fun value -> shown value = shown wanted && value <> `Null)
              | "<>" | "!=" -> Some (fun value -> shown value <> shown wanted && value <> `Null)
              | "<" -> Some (fun value -> order value < 0)
              | ">" -> Some (fun value -> order value > 0)
              | "<=" -> Some (fun value -> order value <= 0)
              | ">=" -> Some (fun value -> order value >= 0)
              | _ -> None
            in
            Option.fold ~none:(Error (failure "syntax_error" op ("operator does not exist: " ^ op))) ~some:(fun test -> condition column test rest) test)
    | _ -> Error (failure "syntax_error" "WHERE" "syntax error in WHERE")
  in
  let filtered table words =
    match words with
    | `Name "where" :: rest -> Result.map (fun (tests, after) -> (List.filter (fun row -> List.for_all (fun test -> test row) tests) table.rows, after)) (conditions table rest)
    | _ -> Ok (table.rows, words)
  in
  let select words =
    let rec projection words acc =
      match words with
      | `Name "from" :: `Name table :: rest -> Ok (List.rev acc, table, rest)
      | `Symbol "*" :: rest -> projection rest (`All :: acc)
      | `Name "count" :: `Symbol "(" :: `Symbol "*" :: `Symbol ")" :: rest -> projection rest (`Count :: acc)
      | `Name column :: rest -> projection rest (`Column column :: acc)
      | `Symbol "," :: rest -> projection rest acc
      | _ -> Error (failure "syntax_error" "SELECT" "syntax error in the select list")
    in
    Result.bind (projection words []) (fun (picked, name, rest) ->
        Result.bind (named name) (fun table ->
            let names = List.map (fun c -> c.column) table.columns in
            Result.bind (filtered table rest) (fun (rows, rest) ->
                let grouped, rest = match rest with `Name "group" :: `Name "by" :: `Name column :: more -> (Some column, more) | _ -> (None, rest) in
                let ordered, rest =
                  match rest with
                  | `Name "order" :: `Name "by" :: `Name column :: `Name "desc" :: more -> (Some (column, `Descending), more)
                  | `Name "order" :: `Name "by" :: `Name column :: `Name "asc" :: more | `Name "order" :: `Name "by" :: `Name column :: more -> (Some (column, `Ascending), more)
                  | _ -> (None, rest)
                in
                let limit, rest = match rest with `Name "limit" :: `Number n :: more -> (Some n, more) | _ -> (None, rest) in
                let offset, rest = match rest with `Name "offset" :: `Number n :: more -> (n, more) | _ -> (0, rest) in
                match rest with
                | _ :: _ -> Error (failure "syntax_error" name "the demo database understands SELECT … FROM … WHERE … GROUP BY … ORDER BY … LIMIT … OFFSET …")
                | [] ->
                    Result.bind
                      (Option.fold ~none:(Ok rows)
                         ~some:(fun (column, direction) ->
                           Result.map
                             (fun index ->
                               let sorted = List.stable_sort (fun a b -> compare (List.nth a index) (List.nth b index)) rows in
                               match direction with `Ascending -> sorted | `Descending -> List.rev sorted)
                             (column_of table column))
                         ordered)
                      (fun rows ->
                        let page items = List.filteri (fun i _ -> i >= offset && Option.fold ~none:true ~some:(fun n -> i < offset + n) limit) items in
                        match (grouped, picked) with
                        | Some column, _ ->
                            Result.map
                              (fun index ->
                                let values = List.sort_uniq compare (List.map (fun row -> List.nth row index) rows) in
                                `List
                                  (page
                                     (List.map
                                        (fun value -> `Assoc [ (column, value); ("count", `Int (List.length (List.filter (fun row -> List.nth row index = value) rows))) ])
                                        values)))
                              (column_of table column)
                        | None, [ `Count ] -> Ok (`List [ `Assoc [ ("count", `Int (List.length rows)) ] ])
                        | None, picked ->
                            Result.map
                              (fun columns -> `List (List.map (fun row -> `Assoc (List.map (fun (key, index) -> (key, List.nth row index)) columns)) (page rows)))
                              (List.fold_right
                                 (fun pick kept ->
                                   Result.bind kept (fun rest ->
                                       match pick with
                                       | `All -> Ok (List.mapi (fun i key -> (key, i)) names @ rest)
                                       | `Count -> Error (failure "grouping_error" "count" "count(*) needs GROUP BY next to other columns")
                                       | `Column column -> Result.map (fun index -> (column, index) :: rest) (column_of table column)))
                                 picked (Ok []))))))
  in
  let changed table rows = tables := List.map (fun t -> if t.table = table.table then { t with rows } else t) !tables in
  let update words =
    match words with
    | `Name name :: `Name "set" :: rest ->
        Result.bind (named name) (fun table ->
            let rec assignments words acc =
              match words with
              | `Name column :: `Symbol "=" :: value :: more -> (
                  match literal value with
                  | None -> Error (failure "syntax_error" column "expected a value")
                  | Some value -> Result.bind (column_of table column) (fun index -> match more with `Symbol "," :: more -> assignments more ((index, value) :: acc) | _ -> Ok ((index, value) :: acc, more)))
              | _ -> Error (failure "syntax_error" "SET" "syntax error in SET")
            in
            Result.bind (assignments rest []) (fun (sets, rest) ->
                Result.bind (filtered table rest) (fun (hit, _) ->
                    changed table (List.map (fun row -> if List.memq row hit then List.mapi (fun i value -> Option.value ~default:value (List.assoc_opt i sets)) row else row) table.rows);
                    Ok (`List []))))
    | _ -> Error (failure "syntax_error" "UPDATE" "syntax error in UPDATE")
  in
  let delete words =
    match words with
    | `Name "from" :: `Name name :: rest ->
        Result.bind (named name) (fun table ->
            Result.map
              (fun (hit, _) ->
                changed table (List.filter (fun row -> not (List.memq row hit)) table.rows);
                `List [])
              (filtered table rest))
    | _ -> Error (failure "syntax_error" "DELETE" "syntax error in DELETE")
  in
  let statement sql =
    Result.bind (tokens sql) (fun words ->
        match words with
        | `Name "select" :: rest -> Result.map (fun rows -> (`Select, rows)) (select rest)
        | `Name "update" :: rest -> Result.map (fun rows -> (`Change, rows)) (update rest)
        | `Name "delete" :: rest -> Result.map (fun rows -> (`Change, rows)) (delete rest)
        | _ -> Error (failure "syntax_error" sql "the demo database runs SELECT, UPDATE and DELETE"))
  in
  let constraint_kind index = match index.uniqueness with Primary -> "PRIMARY KEY" | Unique -> "UNIQUE" | Lookup -> "" in
  let definition table index =
    Printf.sprintf "CREATE %sINDEX %s ON public.%s USING btree (%s)" (match index.uniqueness with Primary | Unique -> "UNIQUE " | Lookup -> "") index.index table.table (String.concat ", " index.on)
  in
  let scans table index = (String.length table.table * 1931 + String.length index.index * 377 + List.length table.rows * 59) mod 90_000 in
  let schema = `String "public" in
  [
    {
      Tool.name = "list_tables";
      about = "Lists detailed schema information (object type, columns, constraints, indexes, triggers, owner, comment) as JSON for user-created tables of " ^ world.database ^ ".";
      access = Tool.Reads;
      fields =
        [
          Tool.optional "table_names" `String "Optional: A comma-separated list of table names. If empty, details for all tables will be listed.";
          Tool.optional "output_format" `String "Optional: Use 'simple' for names only or 'detailed' for full info.";
        ];
      run =
        (fun arguments ->
          let wanted = List.filter (fun name -> name <> "") (List.map String.trim (String.split_on_char ',' (Option.value ~default:"" (Tool.text arguments "table_names")))) in
          let shown = List.filter (fun t -> wanted = [] || List.mem t.table wanted) (List.sort (fun a b -> compare a.table b.table) !tables) in
          match Tool.text arguments "output_format" with
          | Some ("simple" | "detailed") | None ->
              Ok
                (`List
                   (List.map
                      (fun table ->
                        let details =
                          if Tool.text arguments "output_format" = Some "simple" then `Assoc [ ("name", `String table.table) ]
                          else
                            `Assoc
                              [
                                ("schema_name", schema);
                                ("object_name", `String table.table);
                                ("object_type", `String "TABLE");
                                ("owner", `String world.database);
                                ("comment", `Null);
                                ( "columns",
                                  `List
                                    (List.mapi
                                       (fun i c ->
                                         `Assoc
                                           [
                                             ("column_name", `String c.column);
                                             ("data_type", `String c.kind);
                                             ("ordinal_position", `Int (i + 1));
                                             ("is_not_nullable", `Bool (c.nullability = Not_null));
                                             ("column_default", Option.fold ~none:`Null ~some:(fun d -> `String d) c.default);
                                             ("column_comment", `Null);
                                           ])
                                       table.columns) );
                                ( "constraints",
                                  `List
                                    (List.filter_map
                                       (fun index ->
                                         match index.uniqueness with
                                         | Lookup -> None
                                         | Primary | Unique ->
                                             Some
                                               (`Assoc
                                                  [
                                                    ("constraint_name", `String index.index);
                                                    ("constraint_type", `String (constraint_kind index));
                                                    ("constraint_definition", `String (constraint_kind index ^ " (" ^ String.concat ", " index.on ^ ")"));
                                                    ("constraint_columns", `List (List.map (fun c -> `String c) index.on));
                                                    ("foreign_key_referenced_table", `Null);
                                                    ("foreign_key_referenced_columns", `Null);
                                                  ]))
                                       table.indexes
                                    @ List.map
                                        (fun r ->
                                          `Assoc
                                            [
                                              ("constraint_name", `String r.constraint_name);
                                              ("constraint_type", `String "FOREIGN KEY");
                                              ( "constraint_definition",
                                                `String (Printf.sprintf "FOREIGN KEY (%s) REFERENCES %s(%s) ON UPDATE CASCADE ON DELETE CASCADE" r.from r.target r.target_column) );
                                              ("constraint_columns", `List [ `String r.from ]);
                                              ("foreign_key_referenced_table", `String r.target);
                                              ("foreign_key_referenced_columns", `List [ `String r.target_column ]);
                                            ])
                                        table.references) );
                                ( "indexes",
                                  `List
                                    (List.map
                                       (fun index ->
                                         `Assoc
                                           [
                                             ("index_name", `String index.index);
                                             ("index_definition", `String (definition table index));
                                             ("is_unique", `Bool (index.uniqueness <> Lookup));
                                             ("is_primary", `Bool (index.uniqueness = Primary));
                                             ("index_method", `String "btree");
                                             ("index_columns", `List (List.map (fun c -> `String c) index.on));
                                           ])
                                       table.indexes) );
                                ("triggers", `List []);
                              ]
                        in
                        `Assoc [ ("schema_name", schema); ("object_name", `String table.table); ("object_details", details) ])
                      shown))
          | Some other -> Error (failure "invalid_output_format" other "output_format must be 'simple' or 'detailed'"));
    };
    {
      name = "list_indexes";
      about = "Lists available user indexes in the database, with their size and usage.";
      access = Tool.Reads;
      fields =
        [
          Tool.optional "schema_name" `String "Optional: a text to filter results by schema name.";
          Tool.optional "table_name" `String "Optional: a text to filter results by table name.";
          Tool.optional "index_name" `String "Optional: a text to filter results by index name.";
          Tool.optional "only_unused" `Boolean "Optional: If true, only returns indexes that have never been used.";
          Tool.optional "limit" `Integer "Optional: The maximum number of rows to return. Default is 50";
        ];
      run =
        (fun arguments ->
          let keeps key value = Option.fold ~none:true ~some:(fun wanted -> wanted = "" || wanted = value) (Tool.text arguments key) in
          let rows =
            List.concat_map
              (fun table ->
                List.map
                  (fun index ->
                    let used = scans table index in
                    (table, index, used))
                  table.indexes)
              !tables
            |> List.filter (fun (table, index, used) ->
                   keeps "table_name" table.table && keeps "index_name" index.index && keeps "schema_name" "public"
                   && Tool.flag arguments "only_unused" ~set:(used = 0) ~unset:true)
            |> List.filteri (fun i _ -> i < Tool.number arguments "limit" ~default:50)
          in
          Ok
            (`List
               (List.map
                  (fun (table, index, used) ->
                    `Assoc
                      [
                        ("schema_name", schema);
                        ("table_name", `String table.table);
                        ("index_name", `String index.index);
                        ("index_type", `String "btree");
                        ("is_unique", `Bool (index.uniqueness <> Lookup));
                        ("is_primary", `Bool (index.uniqueness = Primary));
                        ("index_definition", `String (definition table index));
                        ("index_size_bytes", `Int (16384 + (List.length table.rows * 8192)));
                        ("index_scans", `Int used);
                        ("tuples_read", `Int (used * 3));
                        ("tuples_fetched", `Int (used * 2));
                        ("is_used", `Bool (used > 0));
                      ])
                  rows)));
    };
    {
      name = "list_table_stats";
      about = "Lists table statistics: size, scans, live and dead rows, and maintenance times.";
      access = Tool.Reads;
      fields =
        [
          Tool.optional "schema_name" `String "Optional: A specific schema name to filter by";
          Tool.optional "table_name" `String "Optional: A specific table name to filter by";
          Tool.optional "owner" `String "Optional: A specific owner to filter by";
          Tool.optional "sort_by" `String "Optional: The column to sort by";
          Tool.optional "limit" `Integer "Optional: The maximum number of results to return";
        ];
      run =
        (fun arguments ->
          Ok
            (`List
               (List.filter_map
                  (fun table ->
                    if Option.fold ~none:false ~some:(fun wanted -> wanted <> table.table) (Tool.text arguments "table_name") then None
                    else
                      let live = List.length table.rows in
                      let seq = 40 + (live * 13) and idx = List.fold_left (fun sum index -> sum + scans table index) 0 table.indexes in
                      Some
                        (`Assoc
                           [
                             ("schema_name", schema);
                             ("table_name", `String table.table);
                             ("owner", `String world.database);
                             ("total_size_bytes", `Int (24576 + (live * 8192)));
                             ("seq_scan", `Int seq);
                             ("idx_scan", `Int idx);
                             ("idx_scan_ratio_percent", `Float (if seq + idx = 0 then 0. else Float.round (float_of_int idx *. 10000. /. float_of_int (seq + idx)) /. 100.));
                             ("live_rows", `Int live);
                             ("dead_rows", `Int (live / 3));
                             ("dead_row_ratio_percent", `Float (if live = 0 then 0. else Float.round (float_of_int (live / 3) *. 10000. /. float_of_int live) /. 100.));
                             ("n_tup_ins", `Int live);
                             ("n_tup_upd", `Int (live * 2));
                             ("n_tup_del", `Int 0);
                             ("last_vacuum", `Null);
                             ("last_autovacuum", `String "2026-11-18 06:12:40+00");
                             ("last_autoanalyze", `String "2026-11-18 08:41:02+00");
                           ]))
                  !tables)));
    };
    {
      name = "database_overview";
      about = "Fetches the current state of the PostgreSQL server: version, whether it is a replica, uptime and connections.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`List
               [
                 `Assoc
                   [
                     ("pg_version", `String world.version);
                     ("is_replica", `Bool false);
                     ("uptime", `String "12 days 03:14:09.52");
                     ("max_connections", `Int 100);
                     ("current_connections", `Int 92);
                     ("active_connections", `Int 37);
                     ("pct_connections_used", `Float 92.0);
                   ];
               ]));
    };
    {
      name = "get_query_plan";
      about = "Generate the execution plan of a statement (EXPLAIN in JSON).";
      access = Tool.Reads;
      fields = [ Tool.required "query" `String "The SQL statement for which you want to generate plan (omit the EXPLAIN keyword)." ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "query") (fun query ->
              Result.bind (tokens query) (fun words ->
                  let rec from words = match words with `Name "from" :: `Name table :: rest -> Some (table, rest) | _ :: rest -> from rest | [] -> None in
                  match from words with
                  | None -> Error (failure "syntax_error" query "no FROM clause to plan")
                  | Some (name, rest) ->
                      Result.map
                        (fun table ->
                          let filter = match rest with `Name "where" :: `Name column :: _ -> Some column | _ -> None in
                          let index = Option.bind filter (fun column -> List.find_opt (fun index -> List.nth_opt index.on 0 = Some column) table.indexes) in
                          let rows = List.length table.rows in
                          let node =
                            match (index, filter) with
                            | Some index, Some column ->
                                [
                                  ("Node Type", `String "Index Scan");
                                  ("Relation Name", `String table.table);
                                  ("Index Name", `String index.index);
                                  ("Startup Cost", `Float 0.15);
                                  ("Total Cost", `Float 8.17);
                                  ("Plan Rows", `Int 1);
                                  ("Index Cond", `String (Printf.sprintf "(%s = $1)" column));
                                ]
                            | None, Some column ->
                                [
                                  ("Node Type", `String "Seq Scan");
                                  ("Relation Name", `String table.table);
                                  ("Startup Cost", `Float 0.);
                                  ("Total Cost", `Float (float_of_int (rows * 2) +. 1.));
                                  ("Plan Rows", `Int (max 1 (rows / 4)));
                                  ("Filter", `String (Printf.sprintf "(%s = $1)" column));
                                ]
                            | _ ->
                                [ ("Node Type", `String "Seq Scan"); ("Relation Name", `String table.table); ("Startup Cost", `Float 0.); ("Total Cost", `Float (float_of_int rows +. 1.)); ("Plan Rows", `Int rows) ]
                          in
                          `List [ `Assoc [ ("QUERY PLAN", `List [ `Assoc [ ("Plan", `Assoc node) ] ]) ] ])
                        (named name))));
    };
    {
      name = "execute_sql";
      about = "Use this tool to execute a single SQL statement. The demo database runs SELECT (WHERE, GROUP BY, ORDER BY, LIMIT, OFFSET), UPDATE and DELETE.";
      access = Tool.Changes;
      fields = [ Tool.required "sql" `String "The sql to execute." ];
      run = (fun arguments -> Result.bind (Tool.given arguments "sql") (fun sql -> Result.map snd (statement sql)));
    };
  ]

let stripe { World.Stripe.currency; available; pending; intents } =
  let refunded = Hashtbl.create 8 in
  let refunds = ref 0 in
  let intent (id, amount, customer, description, status, error) =
    `Assoc
      [
        ("id", `String id);
        ("amount", `Int amount);
        ("amount_refunded", `Int (Option.value ~default:0 (Hashtbl.find_opt refunded id)));
        ("currency", `String currency);
        ("status", `String status);
        ("customer", `String customer);
        ("description", `String description);
        ("error", `String error);
      ]
  in
  [
    {
      Tool.name = "retrieve_balance";
      about = "Account balance in the smallest currency unit.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          let back = Hashtbl.fold (fun _ amount sum -> sum + amount) refunded 0 in
          Ok (`Assoc [ ("available", `Int (available - back)); ("pending", `Int pending); ("currency", `String currency) ]));
    };
    {
      name = "list_payment_intents";
      about = "Today's payments, amounts in the smallest currency unit.";
      access = Tool.Reads;
      fields = [ Tool.optional "status" `String "succeeded, processing, requires_payment_method, canceled" ];
      run =
        (fun arguments ->
          let keeps (_, _, _, _, status, _) = Option.fold ~none:true ~some:(fun wanted -> wanted = status) (Tool.text arguments "status") in
          Ok (`Assoc [ ("payment_intents", `List (List.map intent (List.filter keeps intents))) ]));
    };
    {
      name = "create_refund";
      about = "Refund a payment in full or in part.";
      access = Tool.Changes;
      fields =
        [ Tool.required "payment_intent" `String "Payment id"; Tool.optional "amount" `Integer "Amount in the smallest currency unit, the remainder by default" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "payment_intent") (fun id ->
              Result.bind
                (Option.to_result ~none:(Tool.unknown "payment" (`String id)) (List.find_opt (fun (i, _, _, _, _, _) -> i = id) intents))
                (fun (_, total, _, _, status, _) ->
                  let left = total - Option.value ~default:0 (Hashtbl.find_opt refunded id) in
                  let amount = Tool.number arguments "amount" ~default:left in
                  match status with
                  | "succeeded" when amount > 0 && amount <= left ->
                      Hashtbl.replace refunded id (total - left + amount);
                      incr refunds;
                      Ok
                        (`Assoc
                           [
                             ("id", `String ("re_3QKr" ^ string_of_int !refunds));
                             ("payment_intent", `String id);
                             ("amount", `Int amount);
                             ("currency", `String currency);
                             ("status", `String "succeeded");
                             ("created", `String (clock ()));
                           ])
                  | "succeeded" when left = 0 -> Error { Tool.code = "already_refunded"; id = `String id; text = "Payment " ^ id ^ " is already fully refunded" }
                  | "succeeded" -> Error { Tool.code = "out_of_range"; id = `String id; text = Printf.sprintf "You can refund 1 to %d" left }
                  | other -> Error { Tool.code = "not_refundable"; id = `String id; text = "Payment is " ^ other ^ ", nothing to refund" })));
    };
  ]

let aws (world : World.Aws.t) =
  let states = Hashtbl.of_seq (List.to_seq (List.map (fun id -> (id, "stopped")) world.stopped)) in
  let state id = Option.value ~default:"running" (Hashtbl.find_opt states id) in
  let failure code id text = { Tool.code; id = `String id; text } in
  let instance (id, name, kind, zone, _) =
    `Assoc
      [
        ("InstanceId", `String id);
        ("InstanceType", `String kind);
        ("State", `Assoc [ ("Code", `Int (match state id with "running" -> 16 | "pending" -> 0 | "stopping" -> 64 | _ -> 80)); ("Name", `String (state id)) ]);
        ("Placement", `Assoc [ ("AvailabilityZone", `String zone) ]);
        ("PrivateIpAddress", `String (Printf.sprintf "10.0.%d.%d" (Char.code zone.[String.length zone - 1] - 96) (10 + (Hashtbl.hash id mod 200))));
        ("LaunchTime", `String "2026-11-06T07:12:00Z");
        ("Tags", `List [ `Assoc [ ("Key", `String "Name"); ("Value", `String name) ] ]);
      ]
  in
  let ids params =
    match Yojson.Safe.Util.member "InstanceIds" params with
    | `List (_ :: _ as given) ->
        List.fold_right
          (fun id found ->
            Result.bind found (fun rest ->
                match id with
                | `String id when List.exists (fun (known, _, _, _, _) -> known = id) world.instances -> Ok (id :: rest)
                | other -> Error (failure "InvalidInstanceID.NotFound" (Yojson.Safe.to_string other) "The instance ID does not exist")))
          given (Ok [])
    | _ -> Error (failure "MissingParameter" "InstanceIds" "The request must contain the parameter InstanceIds")
  in
  let moved params key ~from ~into =
    Result.map
      (fun found ->
        let changes =
          List.map
            (fun id ->
              let before = state id in
              if List.mem before from then Hashtbl.replace states id into;
              `Assoc
                [
                  ("InstanceId", `String id);
                  ("PreviousState", `Assoc [ ("Name", `String before) ]);
                  ("CurrentState", `Assoc [ ("Name", `String (state id)) ]);
                ])
            found
        in
        `Assoc [ (key, `List changes) ])
      (ids params)
  in
  let alarm (name, alarm_state, namespace, metric, threshold, since) =
    let comparison, limit =
      match String.split_on_char ' ' threshold with
      | op :: number :: _ ->
          ( (match op with "<" -> "LessThanThreshold" | ">=" -> "GreaterThanOrEqualToThreshold" | "<=" -> "LessThanOrEqualToThreshold" | _ -> "GreaterThanThreshold"),
            Scanf.sscanf_opt number "%f" Fun.id |> Option.value ~default:0. )
      | _ -> ("GreaterThanThreshold", 0.)
    in
    `Assoc
      [
        ("AlarmName", `String name);
        ("AlarmDescription", `String (metric ^ " " ^ threshold));
        ("StateValue", `String alarm_state);
        ("StateUpdatedTimestamp", `String ("2026-11-18T" ^ since ^ ":00Z"));
        ("StateReason", `String (if alarm_state = "ALARM" then "Threshold Crossed: 1 datapoint was " ^ threshold else "Insufficient Data: 1 datapoint was unknown"));
        ("Namespace", `String namespace);
        ("MetricName", `String metric);
        ("ComparisonOperator", `String comparison);
        ("Threshold", `Float limit);
        ("Period", `Int 300);
        ("EvaluationPeriods", `Int 1);
      ]
  in
  let operation service name params =
    match (String.lowercase_ascii service, name) with
    | "sts", "GetCallerIdentity" ->
        Ok (`Assoc [ ("Account", `String world.account_id); ("Arn", `String ("arn:aws:iam::" ^ world.account_id ^ ":user/" ^ world.account)); ("UserId", `String "AIDAEXAMPLETEAIDE") ])
    | "ec2", "DescribeInstances" -> Ok (`Assoc [ ("Reservations", `List [ `Assoc [ ("ReservationId", `String "r-0demo"); ("Instances", `List (List.map instance world.instances)) ] ]) ])
    | "ec2", "StartInstances" -> moved params "StartingInstances" ~from:[ "stopped" ] ~into:"running"
    | "ec2", "StopInstances" -> moved params "StoppingInstances" ~from:[ "running" ] ~into:"stopped"
    | "ec2", "RebootInstances" -> Result.map (fun _ -> `Assoc []) (ids params)
    | "cloudwatch", "DescribeAlarms" ->
        let wanted = Yojson.Safe.Util.(to_string_option (member "StateValue" params)) in
        Ok (`Assoc [ ("MetricAlarms", `List (List.map alarm (List.filter (fun (_, s, _, _, _, _) -> Option.fold ~none:true ~some:(fun w -> w = s) wanted) world.alarms))) ])
    | "cloudwatch", "GetMetricStatistics" ->
        let fallback, others = world.metrics in
        let asked = Yojson.Safe.Util.(to_string_option (member "MetricName" params)) in
        let _, _, metric, unit, values =
          Option.value ~default:fallback (Option.bind asked (fun asked -> List.find_opt (fun (_, _, metric, _, _) -> metric = asked) (fallback :: others)))
        in
        Ok
          (`Assoc
             [
               ("Label", `String metric);
               ( "Datapoints",
                 `List
                   (List.mapi
                      (fun i value ->
                        `Assoc
                          [ ("Timestamp", `String (Printf.sprintf "2026-11-18T%02d:%02d:00Z" (8 + (i / 6)) (i mod 6 * 10))); ("Average", `Float value); ("Unit", `String unit) ])
                      values) );
             ])
    | "cloudwatch", "ListMetrics" ->
        let fallback, others = world.metrics in
        Ok
          (`Assoc
             [ ("Metrics", `List (List.map (fun (_, namespace, metric, _, _) -> `Assoc [ ("Namespace", `String namespace); ("MetricName", `String metric); ("Dimensions", `List []) ]) (fallback :: others))) ])
    | "lambda", "ListFunctions" ->
        Ok
          (`Assoc
             [
               ( "Functions",
                 `List
                   (List.map
                      (fun (f : World.Aws.lambda) ->
                        `Assoc
                          [
                            ("FunctionName", `String f.function_name);
                            ("FunctionArn", `String (String.concat ":" [ "arn:aws:lambda"; world.region; world.account_id; "function"; f.function_name ]));
                            ("Runtime", `String f.runtime);
                            ("MemorySize", `Int f.memory);
                            ("Timeout", `Int f.timeout);
                            ("LastModified", `String f.modified);
                          ])
                      world.functions) );
             ])
    | "s3", "ListBuckets" ->
        Ok (`Assoc [ ("Buckets", `List (List.map (fun (b : World.Aws.bucket) -> `Assoc [ ("Name", `String b.bucket); ("CreationDate", `String b.created) ]) world.buckets)) ])
    | _ -> Error (failure "unsupported_operation" (service ^ ":" ^ name) "The demo account answers a few EC2, CloudWatch, Lambda, S3 and STS operations")
  in
  let calls code =
    let n = String.length code in
    let find_from i needle =
      let m = String.length needle in
      let rec at j = if j + m > n then None else if String.sub code j m = needle then Some j else at (j + 1) in
      at i
    in
    let quoted text key =
      let needle = key ^ "=\"" in
      let m = String.length needle in
      let rec at j = if j + m > String.length text then None else if String.sub text j m = needle then Some (j + m) else at (j + 1) in
      Option.bind (at 0) (fun start -> Option.map (fun stop -> String.sub text start (stop - start)) (String.index_from_opt text start '"'))
    in
    let rec closing i depth = if i >= n then None else match code.[i] with '(' -> closing (i + 1) (depth + 1) | ')' -> if depth = 0 then Some i else closing (i + 1) (depth - 1) | _ -> closing (i + 1) depth in
    let key_before start =
      let line_start = match String.rindex_from_opt code (max 0 (start - 1)) '\n' with Some j -> j + 1 | None -> 0 in
      let line = String.sub code line_start (start - line_start) in
      match String.split_on_char '"' line with [ _; key; rest ] when String.contains rest ':' -> Some key | _ -> None
    in
    let rec scan i found =
      match find_from i "call_boto3(" with
      | None -> Ok (List.rev found)
      | Some start -> (
          let inside = start + String.length "call_boto3(" in
          match closing inside 0 with
          | None -> Error (failure "SyntaxError" "call_boto3" "'(' was never closed")
          | Some stop -> (
              let arguments = String.sub code inside (stop - inside) in
              let params =
                Option.fold ~none:(Ok (`Assoc []))
                  ~some:(fun at ->
                    let text = String.sub arguments (at + 7) (String.length arguments - at - 7) in
                    match Yojson.Safe.from_string (String.trim text) with
                    | json -> Ok json
                    | exception Yojson.Json_error _ -> (
                        match String.rindex_opt text '}' with
                        | Some last -> (
                            match Yojson.Safe.from_string (String.sub text 0 (last + 1)) with
                            | json -> Ok json
                            | exception Yojson.Json_error report -> Error (failure "SyntaxError" "params" report))
                        | None -> Error (failure "SyntaxError" "params" "params must be a dict literal")))
                  (let needle = "params=" in
                   let m = String.length needle in
                   let rec at j = if j + m > String.length arguments then None else if String.sub arguments j m = needle then Some j else at (j + 1) in
                   at 0)
              in
              match (quoted arguments "service_name", quoted arguments "operation_name", params) with
              | Some service, Some name, Ok params -> scan (stop + 1) ((key_before start, service, name, params) :: found)
              | _, _, Error problem -> Error problem
              | None, _, _ | _, None, _ -> Error (failure "TypeError" "call_boto3" "call_boto3 needs service_name and operation_name as string literals")))
    in
    scan 0 []
  in
  [
    {
      Tool.name = "aws___list_regions";
      about = "Retrieve a list of all AWS regions, including their identifiers and names.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ( "regions",
                   `List
                     (List.map
                        (fun (id, name) -> `Assoc [ ("region_id", `String id); ("region_long_name", `String name) ])
                        [ ("us-east-1", "US East (N. Virginia)"); ("us-west-2", "US West (Oregon)"); ("eu-central-1", "Europe (Frankfurt)"); ("eu-west-1", "Europe (Ireland)"); ("ap-northeast-1", "Asia Pacific (Tokyo)") ]) );
               ]));
    };
    {
      name = "aws___run_script";
      about =
        "Execute Python code with AWS API access via `await call_boto3(service_name=..., operation_name=..., params={...})`. The demo account runs scripts whose result is one call_boto3 call, or a dict of them, with string-literal names and a JSON dict of params.";
      access = Tool.Changes;
      fields = [ Tool.required "code" `String "Python code to execute" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "code") (fun code ->
              Result.bind (calls code) (fun found ->
                  let answers =
                    List.fold_right
                      (fun (key, service, name, params) rest -> Result.bind rest (fun rest -> Result.map (fun answer -> (key, service, name, answer) :: rest) (operation service name params)))
                      found (Ok [])
                  in
                  Result.bind answers (fun answers ->
                      let api_calls =
                        `List (List.map (fun (_, service, name, _) -> `Assoc [ ("service_name", `String service); ("operation_name", `String name); ("region_name", `String world.region); ("status", `String "success") ]) answers)
                      in
                      match answers with
                      | [] -> Error (failure "no_api_calls" "call_boto3" "The script calls no AWS API")
                      | [ (None, _, _, answer) ] -> Ok (`Assoc [ ("return_value", answer); ("api_calls", api_calls) ])
                      | several ->
                          Ok
                            (`Assoc
                               [
                                 ("return_value", `Assoc (List.mapi (fun i (key, _, _, answer) -> (Option.value ~default:(string_of_int i) key, answer)) several));
                                 ("api_calls", api_calls);
                               ])))));
    };
  ]

let cloudflare { World.Cloudflare.zones; requests; errors; workers } =
  let ((_, main, _, traffic, _) as first), others = zones in
  let purged = Hashtbl.create 5 in
  let zone (id, name, plan, requests, threats) =
    `Assoc
      [
        ("id", `String id);
        ("name", `String name);
        ("status", `String "active");
        ("plan", `String plan);
        ("requests", `Int requests);
        ("threats", `Int threats);
        ("last_purge", `String (Option.value ~default:"yesterday 18:12" (Hashtbl.find_opt purged name)));
      ]
  in
  let found name = Option.to_result ~none:(Tool.unknown "zone" (`String name)) (List.find_opt (fun (_, n, _, _, _) -> n = name) (first :: others)) in
  [
    {
      Tool.name = "zones_list";
      about = "Zones of the account with traffic for the last day.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("zones", `List (List.map zone (first :: others))) ]));
    };
    {
      name = "get_zone_analytics";
      about = "Zone requests and 5xx over two hours in 10-minute steps.";
      access = Tool.Reads;
      fields = [ Tool.optional "zone" `String ("Domain, " ^ main ^ " by default") ];
      run =
        (fun arguments ->
          let name = Option.value ~default:main (Tool.text arguments "zone") in
          Result.map
            (fun (_, _, _, daily, _) ->
              let scaled values = List.map (fun value -> Float.round (value *. float_of_int daily /. float_of_int traffic)) values in
              `Assoc
                [
                  ("zone", `String name);
                  ("requests", series ~start:(8, 0) ~step:10 (scaled requests));
                  ("errors", series ~start:(8, 0) ~step:10 (scaled errors));
                ])
            (found name));
    };
    {
      name = "workers_list";
      about = "Cloudflare Workers in the account.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ( "workers",
                   `List
                     (List.map
                        (fun (name, route, requests, errors, updated) ->
                          `Assoc
                            [ ("name", `String name); ("route", `String route); ("requests", `Int requests); ("errors", `Int errors); ("updated", `String updated) ])
                        workers) );
               ]));
    };
    {
      name = "purge_cache";
      about = "Purge a zone's cache entirely or for one path.";
      access = Tool.Changes;
      fields = [ Tool.required "zone" `String "Domain"; Tool.optional "path" `String "Path; without it, the whole cache" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "zone") (fun name ->
              Result.map
                (fun chosen ->
                  Hashtbl.replace purged name (clock ());
                  `Assoc [ ("zone", zone chosen); ("purged", `String (Option.value ~default:"everything" (Tool.text arguments "path"))) ])
                (found name)));
    };
  ]

let actions { World.Actions.repository; runs; run_states; jobs; job_states; failures } =
  let run_states = Hashtbl.of_seq (List.to_seq run_states) in
  let job_states = Hashtbl.of_seq (List.to_seq job_states) in
  let run (id, name, branch, pr, event, actor, duration, started) =
    let status, conclusion =
      match Option.value ~default:`Queued (Hashtbl.find_opt run_states id) with
      | `Queued -> ("queued", `Null)
      | `In_progress -> ("in_progress", `Null)
      | `Success -> ("completed", `String "success")
      | `Failure -> ("completed", `String "failure")
      | `Cancelled -> ("completed", `String "cancelled")
    in
    `Assoc
      [
        ("id", `Int id);
        ("name", `String name);
        ("branch", `String branch);
        ("pr", Option.fold ~none:`Null ~some:(fun number -> `Int number) pr);
        ("event", `String event);
        ("status", `String status);
        ("conclusion", conclusion);
        ("actor", `String actor);
        ("duration", `Int duration);
        ("started", `String started);
      ]
  in
  let job (id, _, name, duration) =
    let status, conclusion, step =
      match Option.value ~default:`Queued (Hashtbl.find_opt job_states id) with
      | `Queued -> ("queued", `Null, `Null)
      | `In_progress -> ("in_progress", `Null, `Null)
      | `Success -> ("completed", `String "success", `Null)
      | `Failed_at step -> ("completed", `String "failure", `String step)
    in
    `Assoc
      [ ("id", `Int id); ("name", `String name); ("status", `String status); ("conclusion", conclusion); ("duration", `Int duration); ("failed_step", step) ]
  in
  let found arguments =
    Result.bind (Tool.given_number arguments "run_id") (fun id ->
        Option.to_result ~none:(Tool.unknown "run" (`Int id)) (List.find_opt (fun (i, _, _, _, _, _, _, _) -> i = id) runs))
  in
  [
    {
      Tool.name = "list_workflow_runs";
      about = "GitHub Actions runs in " ^ repository ^ ", newest first.";
      access = Tool.Reads;
      fields = [ Tool.optional "branch" `String "Branch, e.g. main" ];
      run =
        (fun arguments ->
          let keeps (_, _, branch, _, _, _, _, _) = Option.fold ~none:true ~some:(fun wanted -> wanted = branch) (Tool.text arguments "branch") in
          Ok (`Assoc [ ("workflow_runs", `List (List.map run (List.filter keeps runs))) ]));
    };
    {
      name = "list_workflow_jobs";
      about = "Jobs of one run.";
      access = Tool.Reads;
      fields = [ Tool.required "run_id" `Integer "Run id" ];
      run =
        (fun arguments ->
          Result.map
            (fun (id, _, _, _, _, _, _, _) -> `Assoc [ ("jobs", `List (List.map job (List.filter (fun (_, owner, _, _) -> owner = id) jobs))) ])
            (found arguments));
    };
    {
      name = "get_job_logs";
      about = "Job log.";
      access = Tool.Reads;
      fields = [ Tool.required "job_id" `Integer "Job id" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given_number arguments "job_id") (fun id ->
              Option.to_result ~none:(Tool.unknown "job" (`Int id))
                (Option.map
                   (fun (_, _, name, _) ->
                     let lines =
                       match Option.value ~default:`Queued (Hashtbl.find_opt job_states id) with
                       | `Failed_at step -> Option.value ~default:[ "Running " ^ step; "Failed" ] (List.assoc_opt step failures)
                       | `Success -> [ "Running " ^ name; "All checks passed" ]
                       | `In_progress -> [ "Running " ^ name ^ "…" ]
                       | `Queued -> [ "Waiting for a runner…" ]
                     in
                     `Assoc [ ("job_id", `Int id); ("lines", `List (List.map (fun line -> `String line) lines)) ])
                   (List.find_opt (fun (i, _, _, _) -> i = id) jobs))));
    };
    {
      name = "rerun_failed_jobs";
      about = "Rerun the failed jobs of a run.";
      access = Tool.Changes;
      fields = [ Tool.required "run_id" `Integer "Run id" ];
      run =
        (fun arguments ->
          Result.bind (found arguments) (fun ((id, _, _, _, _, _, _, _) as found) ->
              match Hashtbl.find_opt run_states id with
              | Some `Failure ->
                  Hashtbl.replace run_states id `In_progress;
                  List.iter
                    (fun (job, owner, _, _) ->
                      match Hashtbl.find_opt job_states job with
                      | Some (`Failed_at _) when owner = id -> Hashtbl.replace job_states job `In_progress
                      | _ -> ())
                    jobs;
                  Ok (run found)
              | _ -> Error { Tool.code = "no_failed_jobs"; id = `Int id; text = Printf.sprintf "Run %d has no failed jobs" id }));
    };
  ]

let launchdarkly { World.Launchdarkly.project; flags; states } =
  let states = Hashtbl.of_seq (List.to_seq states) in
  let flag (key, name, maintainer, issue, _) =
    let state, rollout, updated = Option.value ~default:(`Off, 0, "") (Hashtbl.find_opt states key) in
    [
      ("key", `String key);
      ("name", `String name);
      ("kind", `String "boolean");
      ("on", `Bool (state = `On));
      ("rollout", `Int rollout);
      ("environment", `String "production");
      ("maintainer", `String maintainer);
      ("issue", `String issue);
      ("updated", `String updated);
    ]
  in
  let found arguments =
    Result.bind (Tool.given arguments "flagKey") (fun key ->
        Option.to_result ~none:(Tool.unknown "flag" (`String key)) (List.find_opt (fun (k, _, _, _, _) -> k = key) flags))
  in
  [
    {
      Tool.name = "list-feature-flags";
      about = "Flags of the " ^ project ^ " project in the production environment.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("flags", `List (List.map (fun found -> `Assoc (flag found)) flags)) ]));
    };
    {
      name = "get-feature-flag";
      about = "One flag with its description.";
      access = Tool.Reads;
      fields = [ Tool.required "flagKey" `String "Flag key" ];
      run =
        (fun arguments ->
          Result.map (fun ((_, _, _, _, description) as found) -> `Assoc (flag found @ [ ("description", `String description) ])) (found arguments));
    };
    {
      name = "patch-feature-flag";
      about = "Turn a flag on or off and set its rollout percentage. Without state it toggles the flag.";
      access = Tool.Changes;
      fields =
        [
          Tool.required "flagKey" `String "Flag key";
          Tool.optional "state" `String "on or off";
          Tool.optional "rollout" `Integer "Percentage of users, 0–100";
        ];
      run =
        (fun arguments ->
          Result.bind (found arguments) (fun ((key, _, _, _, _) as found) ->
              let current, rollout, _ = Option.value ~default:(`Off, 0, "") (Hashtbl.find_opt states key) in
              Result.bind
                (Option.fold
                   ~none:
                     (Ok
                        (Option.fold
                           ~none:(match current with `On -> `Off | `Off -> `On)
                           ~some:(fun _ -> current)
                           (Yojson.Safe.Util.to_int_option (Yojson.Safe.Util.member "rollout" arguments))))
                   ~some:(function "on" -> Ok `On | "off" -> Ok `Off | other -> Error { Tool.code = "invalid_state"; id = `String other; text = "state must be on or off, not " ^ other })
                   (Tool.text arguments "state"))
                (fun next ->
                  let percent = Tool.number arguments "rollout" ~default:(match (current, next) with `Off, `On when rollout = 0 -> 100 | _ -> rollout) in
                  if percent < 0 || percent > 100 then Error { Tool.code = "out_of_range"; id = `Int percent; text = "rollout must be between 0 and 100" }
                  else (
                    Hashtbl.replace states key (next, percent, clock ());
                    Ok (`Assoc (flag found))))));
    };
  ]

let posthog { World.Posthog.project; insights } =
  let funnel steps =
    let first = Option.fold ~none:1 ~some:(fun (_, count) -> max 1 count) (List.nth_opt steps 0) in
    `List
      (List.map
         (fun (name, count) ->
           `Assoc [ ("name", `String name); ("count", `Int count); ("conversion", `Float (Float.round (float_of_int count *. 1000. /. float_of_int first) /. 10.)) ])
         steps)
  in
  let summary (id, name, description, updated, shape) =
    [
      ("id", `Int id);
      ("name", `String name);
      ("kind", `String (match shape with World.Posthog.Funnel _ -> "funnel" | World.Posthog.Trend _ -> "trend"));
      ("description", `String description);
      ("updated", `String updated);
    ]
  in
  [
    {
      Tool.name = "insights-get-all";
      about = "Saved insights of the " ^ project ^ " project.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("insights", `List (List.map (fun insight -> `Assoc (summary insight)) insights)) ]));
    };
    {
      name = "insight-get";
      about = "Insight data: trend points or funnel steps.";
      access = Tool.Reads;
      fields = [ Tool.required "insightId" `Integer "Insight id" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given_number arguments "insightId") (fun id ->
              Option.to_result ~none:(Tool.unknown "insight" (`Int id))
                (Option.map
                   (fun ((_, _, _, _, shape) as insight) ->
                     `Assoc (summary insight @ [ (match shape with World.Posthog.Funnel steps -> ("steps", funnel steps) | World.Posthog.Trend { start; step; values } -> ("points", series ~start ~step values)) ]))
                   (List.find_opt (fun (i, _, _, _, _) -> i = id) insights))));
    };
  ]

let docker { World.Docker.containers; states; images; logs; quiet } =
  let states = Hashtbl.of_seq (List.to_seq states) in
  let removed = Hashtbl.create 2 in
  let restarts = Hashtbl.create 4 in
  let ago text =
    let minutes =
      match String.split_on_char ' ' text with
      | [ n; unit; "ago" ] ->
          let n = Option.value ~default:1 (int_of_string_opt n) in
          if String.starts_with ~prefix:"minute" unit then n
          else if String.starts_with ~prefix:"hour" unit then n * 60
          else if String.starts_with ~prefix:"day" unit then n * 1440
          else if String.starts_with ~prefix:"week" unit then n * 10080
          else n * 43200
      | [ n; unit ] ->
          let n = Option.value ~default:1 (int_of_string_opt n) in
          if String.starts_with ~prefix:"minute" unit then n else if String.starts_with ~prefix:"hour" unit then n * 60 else n
      | [ "yesterday" ] -> 1440
      | _ -> 0
    in
    let total = (17 * 1440) + (9 * 60) + 41 - minutes in
    if total < 0 then "2026-10-18T09:41:00Z" else Printf.sprintf "2026-11-%02dT%02d:%02d:00Z" ((total / 1440) + 1) (total mod 1440 / 60) (total mod 60)
  in
  let bytes size =
    Scanf.sscanf_opt size "%d%s" (fun n unit -> match unit with "GB" -> n * 1_000_000_000 | "MB" -> n * 1_000_000 | "kB" -> n * 1000 | _ -> n) |> Option.value ~default:0
  in
  let image_json (id, repository, tag, size, created) =
    let full = id ^ String.make (max 0 (71 - String.length id)) '0' in
    `Assoc
      [
        ("id", `String full);
        ("tags", `List [ `String (repository ^ ":" ^ tag) ]);
        ("short_id", `String (String.sub full 0 (min (String.length full) 17)));
        ("labels", `Assoc []);
        ("repo_tags", `List [ `String (repository ^ ":" ^ tag) ]);
        ("repo_digests", `List []);
        ("created", `String (ago created));
        ("size", `Int (bytes size));
      ]
  in
  let state id = Option.value ~default:(`Up "2 hours") (Hashtbl.find_opt states id) in
  let described (id, name, image, ports) =
    let status, running, exit_code, started, finished =
      match state id with
      | `Up since -> ("running", true, 0, ago since, "0001-01-01T00:00:00Z")
      | `Exited (code, when_) -> ("exited", false, code, ago "2 hours", ago when_)
    in
    let bindings =
      List.filter_map
        (fun binding ->
          match String.split_on_char '>' binding with
          | [ host; inner ] -> (
              match String.split_on_char ':' (String.sub host 0 (String.length host - 1)) with
              | [ ip; port ] -> Some (inner, `List [ `Assoc [ ("HostIp", `String ip); ("HostPort", `String port) ] ])
              | _ -> None)
          | _ -> None)
        (List.filter (fun part -> part <> "") (String.split_on_char ',' (String.concat "" (String.split_on_char ' ' ports))))
    in
      [
        ("id", `String (id ^ String.make 52 '0'));
        ("name", `String name);
        ("short_id", `String id);
        ( "image",
          Option.fold ~none:`Null ~some:image_json
            (List.find_opt (fun (_, repository, tag, _, _) -> repository ^ ":" ^ tag = image) images) );
        ("status", `String status);
        ("labels", `Assoc [ ("com.docker.compose.service", `String name) ]);
        ("ports", `Assoc (if running then bindings else []));
        ("created", `String (ago "2 hours"));
        ( "state",
          `Assoc
            [
              ("Status", `String status);
              ("Running", `Bool running);
              ("ExitCode", `Int exit_code);
              ("StartedAt", `String started);
              ("FinishedAt", `String finished);
              ("Error", `String "");
            ] );
        ("restart_count", `Int (Option.value ~default:0 (Hashtbl.find_opt restarts id)));
        ("networks", `List [ `String "compose_default" ]);
        ("mounts", `List []);
        ("config", `Assoc [ ("hostname", `String id); ("user", `String ""); ("image", `String image) ]);
      ]
  in
  let container found = `Assoc (described found) in
  let present () = List.filter (fun (id, _, _, _) -> not (Hashtbl.mem removed id)) containers in
  let found arguments =
    Result.bind (Tool.given arguments "container_id") (fun wanted ->
        Option.to_result ~none:(Tool.unknown "container" (`String wanted))
          (List.find_opt (fun (id, name, _, _) -> id = wanted || name = wanted || String.starts_with ~prefix:id wanted) (present ())))
  in
  let id_field = Tool.required "container_id" `String "Container ID or name" in
  [
    {
      Tool.name = "list_containers";
      about = "List all Docker containers";
      access = Tool.Reads;
      fields = [ Tool.optional "all" `Boolean "Show all containers (default shows just running)"; Tool.optional "filters" `Object "Filter containers" ];
      run =
        (fun arguments ->
          let shown =
            List.filter
              (fun (id, _, _, _) -> Tool.flag arguments "all" ~set:true ~unset:(match state id with `Up _ -> true | `Exited _ -> false))
              (present ())
          in
          Ok (`Assoc [ ("result", `List (List.map container shown)) ]));
    };
    {
      name = "list_images";
      about = "List Docker images";
      access = Tool.Reads;
      fields = [ Tool.optional "name" `String "Filter images by repository name"; Tool.optional "all" `Boolean "Show all images (default hides intermediate)" ];
      run =
        (fun arguments ->
          let keeps (_, repository, _, _, _) = Option.fold ~none:true ~some:(fun wanted -> mentions repository wanted) (Tool.text arguments "name") in
          Ok (`Assoc [ ("result", `List (List.map image_json (List.filter keeps images))) ]));
    };
    {
      name = "fetch_container_logs";
      about = "Fetch logs for a Docker container";
      access = Tool.Reads;
      fields = [ id_field; Tool.optional "tail" `Integer "Number of lines to show from the end" ];
      run =
        (fun arguments ->
          Result.map
            (fun (_, name, _, _) ->
              let lines = Option.value ~default:quiet (List.assoc_opt name logs) in
              let tail = Tool.number arguments "tail" ~default:100 in
              `Assoc [ ("logs", `List (List.map (fun line -> `String line) (List.filteri (fun i _ -> i >= List.length lines - tail) lines))) ])
            (found arguments));
    };
    {
      name = "start_container";
      about = "Start a Docker container";
      access = Tool.Changes;
      fields = [ id_field ];
      run =
        (fun arguments ->
          Result.map
            (fun ((id, _, _, _) as found) ->
              Hashtbl.replace states id (`Up "0 minutes");
              Hashtbl.replace restarts id (1 + Option.value ~default:0 (Hashtbl.find_opt restarts id));
              container found)
            (found arguments));
    };
    {
      name = "stop_container";
      about = "Stop a Docker container";
      access = Tool.Changes;
      fields = [ id_field ];
      run =
        (fun arguments ->
          Result.map
            (fun ((id, _, _, _) as found) ->
              Hashtbl.replace states id (`Exited (0, "0 minutes ago"));
              container found)
            (found arguments));
    };
    {
      name = "remove_container";
      about = "Remove a Docker container";
      access = Tool.Changes;
      fields = [ id_field; Tool.optional "force" `Boolean "Force remove the container" ];
      run =
        (fun arguments ->
          Result.bind (found arguments) (fun ((id, name, _, _) as found) ->
              match (state id, Tool.flag arguments "force" ~set:`Force ~unset:`Gentle) with
              | `Up _, `Gentle -> Error { Tool.code = "container_running"; id = `String name; text = "Stop the container before removing it, or force the removal" }
              | `Exited _, _ | `Up _, `Force ->
                  let last = described found in
                  Hashtbl.replace removed id ();
                  Ok (`Assoc (List.map (fun (key, value) -> if key = "status" then (key, `String "removed") else (key, value)) last))));
    };
  ]

let servers (world : World.t) : (string * (unit -> Tool.t list)) list =
  [
    ("gitlab", fun () -> gitlab world.World.gitlab);
    ("vercel", fun () -> vercel world.World.vercel);
    ("datadog", fun () -> datadog world.World.datadog);
    ("pagerduty", fun () -> pagerduty world.World.pagerduty);
    ("grafana", fun () -> grafana world.World.grafana);
    ("kubernetes", fun () -> kubernetes world.World.kubernetes);
    ("postgres", fun () -> postgres world.World.postgres);
    ("stripe", fun () -> stripe world.World.stripe);
    ("aws", fun () -> aws world.World.aws);
    ("cloudflare", fun () -> cloudflare world.World.cloudflare);
    ("actions", fun () -> actions world.World.actions);
    ("launchdarkly", fun () -> launchdarkly world.World.launchdarkly);
    ("posthog", fun () -> posthog world.World.posthog);
    ("docker", fun () -> docker world.World.docker);
  ]
