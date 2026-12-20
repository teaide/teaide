open Jsonkit.Primitives

(** The scopes whose main layer an agent may propose. *)
type scope =
  | Person [@name "person"]
  | Person_here [@name "person_here"]
  | Project [@name "project"]
[@@deriving json, jsonschema] [@@compact_variants]

type proposed = {
  scope : scope; [@description "person, person_here or project."]
  source : string; [@description "The whole Elm module."]
}
[@@deriving json, jsonschema]

(** Why nothing was proposed. *)
type refusal = {
  code : string;
  scope : Protocol.layer_scope option; [@option] [@drop_default]
  why : string option; [@option] [@drop_default]
  failure : Protocol.layer_failure option; [@option] [@drop_default]
}
[@@deriving to_json]

type waiting = { proposal : string; path : string; changes : Protocol.layer_change list; capabilities : Protocol.capability list; next : string }
[@@deriving to_json]

let host host log ~session hub =
  let propose ({ scope; source } : proposed) ~given:_ =
    let scope = match scope with Person -> Protocol.Person_scope | Person_here -> Person_here_scope | Project -> Project_scope in
    let refused refusal = Error (refusal_to_json refusal :> Yojson.Safe.t) in
    Lwt.map
      (function
        | Ok (preview : Host.preview) ->
            let (Protocol.Proposal_id proposal) =
              match Layers.Proposal.waiting log ~path:preview.path ~source with
              | Some waiting -> waiting
              | None ->
                  let proposal = Layers.Proposal.next log in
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
                  proposal
            in
            Ok
              (waiting_to_json
                 {
                   proposal;
                   path = preview.path;
                   changes = preview.changes;
                   capabilities = preview.capabilities;
                   next = "The proposal waits in the person's review queue; nothing changes until they accept it.";
                 }
                :> Yojson.Safe.t)
        | Error (`Preview (Host.Unproposable scope)) ->
            refused { code = "not_proposable"; scope = Some scope; why = Some "it changes through review in its own repository"; failure = None }
        | Error (`Preview Host.No_stack) -> refused { code = "no_stack"; scope = None; why = Some "the workspace program has not been built yet"; failure = None }
        | Error (`Preview (Host.Unbuilt failure)) -> refused { code = "does_not_build"; scope = None; why = None; failure = Some failure })
      (Host.preview host ~scope ~source)
  in
  Integration.Hub.host hub ~name:"os" ~title:"Workspace OS" ~category:"TeaIDE"
    ~changed:(fun () -> fst (Lwt.wait ()))
    [
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"propose_layer"
        ~about:
          "Proposes a layer of the workspace program: an Elm module exposing `layer : Layer.Layer msg` (see the Layer library), as the main file of \
           a scope: person (every project), person_here (this project) or project. The core builds the stack with it apart from the running one; if \
           it builds, the proposal waits in the person's review queue with its preview and capability diff, and changes nothing until the person \
           accepts it. Answers {proposal, path, changes, capabilities}, or {code: does_not_build, failure} with the compiler's report."
        Reads
        { schema = proposed_jsonschema; of_json = proposed_of_json }
        propose;
    ]
