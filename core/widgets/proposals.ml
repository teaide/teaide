let host host log ~session hub =
  let failed code fields = `Assoc (("code", `String code) :: fields) in
  let propose arguments =
    let text key = Yojson.Safe.Util.(to_string_option (member key arguments)) in
    let scope =
      match text "scope" with
      | Some "person" -> Ok Protocol.Person_scope
      | Some "person_here" -> Ok Protocol.Person_here_scope
      | Some "project" -> Ok Protocol.Project_scope
      | Some "org" -> Ok Protocol.Org_scope
      | Some other -> Error (failed "unknown_scope" [ ("scope", `String other); ("scopes", `List [ `String "person"; `String "person_here"; `String "project" ]) ])
      | None -> Error (failed "missing_argument" [ ("argument", `String "scope") ])
    in
    match (scope, text "source") with
    | Error refusal, _ -> Lwt.return_error refusal
    | Ok _, None -> Lwt.return_error (failed "missing_argument" [ ("argument", `String "source") ])
    | Ok scope, Some source ->
        Lwt.map
          (function
            | Ok (preview : Host.preview) ->
                let proposal =
                  match Layers.Proposal.waiting log ~path:preview.path ~source with
                  | Some waiting -> waiting
                  | None ->
                      (let proposal = Layers.Proposal.next log in
                       ignore
                         (Log.append log ~session
                            (Layer_proposed
                               {
                                 proposal;
                                 scope;
                                 path = preview.path;
                                 source;
                                 changes = preview.changes;
                                 before = preview.before;
                                 after = preview.after;
                                 capabilities = preview.capabilities;
                               }));
                       proposal)
                in
                let (Protocol.Proposal_id id) = proposal in
                Ok
                  (`Assoc
                     [
                       ("proposal", `String id);
                       ("path", `String preview.path);
                       ("changes", `List (List.map Protocol.layer_change_to_json preview.changes));
                       ("capabilities", `List (List.map Protocol.capability_to_json preview.capabilities));
                       ("next", `String "The proposal waits in the person's review queue; nothing changes until they accept it.");
                     ])
            | Error (`Preview (Host.Unproposable scope)) ->
                Error (failed "not_proposable" [ ("scope", Protocol.layer_scope_to_json scope); ("why", `String "it changes through review in its own repository") ])
            | Error (`Preview Host.No_stack) -> Error (failed "no_stack" [ ("why", `String "the workspace program has not been built yet") ])
            | Error (`Preview (Host.Unbuilt failure)) -> Error (failed "does_not_build" [ ("failure", Protocol.layer_failure_to_json failure) ]))
          (Host.preview host ~scope ~source)
  in
  Integration.Hub.host hub ~name:"os" ~title:"Workspace OS" ~category:"TeaIDE"
    ~changed:(fun () -> fst (Lwt.wait ()))
    [
      {
        tool =
          {
            name = "propose_layer";
            about =
              "Proposes a layer of the workspace program: an Elm module exposing `layer : Layer.Layer msg` (see the Layer library), \
               as the main file of a scope: person (every project), person_here (this project) or project. The core builds the \
               stack with it apart from the running one; if it builds, the proposal waits in the person's review queue with its \
               preview and capability diff, and changes nothing until the person accepts it. Answers {proposal, path, changes, \
               capabilities}, or {code: does_not_build, failure} with the compiler's report.";
            access = Integration.Client.Reads;
            schema =
              `Assoc
                [
                  ("type", `String "object");
                  ( "properties",
                    `Assoc
                      [
                        ("scope", `Assoc [ ("type", `String "string"); ("description", `String "person, person_here or project.") ]);
                        ("source", `Assoc [ ("type", `String "string"); ("description", `String "The whole Elm module.") ]);
                      ] );
                  ("required", `List [ `String "scope"; `String "source" ]);
                ];
            answer = None;
          };
        serve = propose;
      };
    ]
