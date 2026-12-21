open Lwt.Syntax
open Jsonkit.Primitives

type person = {
  runs : Protocol.command -> (Protocol.reply list, Protocol.problem) result Lwt.t;
  tools : Integration.Surface.t;
  calls : client:string -> Integration.Surface.entry -> Yojson.Safe.t -> (Yojson.Safe.t, Yojson.Safe.t) result Lwt.t;
  heard : after:int -> int * Yojson.Safe.t list;
  later : int -> unit Lwt.t;
  drawn : Yojson.Safe.t -> Yojson.Safe.t;
}

type resource = { uri : string; name : string; about : string; mime : string; text : string }

(** Whether a session follows the person's feed. *)
type subscription = Unsubscribed | Subscribed

(** Where a session's notifications go. *)
type sink = Silent | Sink of (Yojson.Basic.t -> unit Lwt.t)

type session = { mutable subscription : subscription; mutable sink : sink; mutable client : string }

(** A document as [resources/list] gives it. *)
type listed = { uri : string; name : string; description : string; mime_type : string [@key "mimeType"] } [@@deriving to_json]

(** A document's words, as [resources/read] gives them. *)
type content = { uri : string; mime_type : string; [@key "mimeType"] text : string } [@@deriving to_json]

(** The answer to [resources/read]. *)
type contents = { contents : content list } [@@deriving to_json]

(** The answer to [resources/list]. *)
type resources = { resources : listed list } [@@deriving to_json]

(** The answer to [resources/templates/list]: there are none. *)
type templates = { resource_templates : Derived.Foreign.t list [@key "resourceTemplates"] } [@@deriving to_json]

(** The answer to [prompts/list]. *)
type prompts = { prompts : Derived.Foreign.t list } [@@deriving to_json]

(** The parameters of [resources/read], [resources/subscribe] and [notifications/resources/updated]. *)
type document = { uri : string option [@option] [@drop_default] } [@@deriving json]

(** The parameters of [prompts/get]. *)
type recipe = { name : string option; [@option] arguments : Derived.Foreign.t Derived.Keyed.t option [@option] } [@@deriving of_json]

(** What a generated tool answers: the replies of its command, or why it did not run. *)
type ran = {
  replies : Derived.Foreign.t list option; [@option] [@drop_default]
  problem : Derived.Foreign.t option; [@option] [@drop_default]
  refused : string option; [@option] [@drop_default]
  fault : Derived.Foreign.t option; [@option] [@drop_default]
}
[@@deriving to_json]

let events = "teaide://events"
let session () = { subscription = Unsubscribed; sink = Silent; client = "An agent" }
let notifying session send = session.sink <- Sink send

let followed person session =
  let rec follow cursor =
    let* () = person.later cursor in
    let cursor, heard = person.heard ~after:cursor in
    let* () =
      match (heard, session.subscription, session.sink) with
      | _ :: _, Subscribed, Sink send ->
          send (Json_rpc.to_json Versioned (Json_rpc.notification ~params:(document_to_json { uri = Some events }) "notifications/resources/updated"))
      | [], _, _ | _, Unsubscribed, _ | _, _, Silent -> Lwt.return_unit
    in
    follow cursor
  in
  follow (fst (person.heard ~after:max_int))

let documents ?feed resources = function
  | Json_rpc.Request { id; method_; params } ->
      let respond result = Some (Json_rpc.answer ~id result) in
      let failed code text = Some (Json_rpc.refusal ~id ~code text) in
      (match method_ with
      | "resources/list" ->
          let listing =
            List.map (fun (resource : resource) -> { uri = resource.uri; name = resource.name; description = resource.about; mime_type = resource.mime }) resources
            @ Option.to_list (Option.map (fun _ ->
                { uri = events; name = "Your feed"; description = "The events your page gets, the last 200, and the cursor after them; subscribe to be told when it moves."; mime_type = "application/json" })
                feed)
          in
          respond (resources_to_json { resources = listing })
      | "resources/templates/list" -> respond (templates_to_json { resource_templates = [] })
      | "resources/read" ->
          let uri = Option.bind (Option.bind params (fun given -> Result.to_option (Derived.Foreign.read document_of_json given))) (fun (document : document) -> document.uri) in
          (match (uri, feed) with
          | Some uri, Some feed when String.equal uri events ->
              respond (contents_to_json { contents = [ { uri; mime_type = "application/json"; text = feed () } ] })
          | Some uri, _ ->
              Option.fold
                ~none:(failed (-32002) ("No resource " ^ uri ^ "."))
                ~some:(fun (resource : resource) -> respond (contents_to_json { contents = [ { uri; mime_type = resource.mime; text = resource.text } ] }))
                (List.find_opt (fun (resource : resource) -> String.equal resource.uri uri) resources)
          | None, _ -> failed (-32602) "The read names no uri.")
      | _ -> None)
  | Notification _ | Answer _ | Refusal _ -> None

let answer resources person session message =
  let ran = { replies = None; problem = None; refused = None; fault = None } in
  let tool_result respond outcome =
    let json = person.drawn (match outcome with Ok json | Error json -> json) in
    respond
      (Mcp_wire.Called.to_json
         {
           content = [ Text (Yojson.Safe.to_string json) ];
           structured = Result.to_option (Result.map (fun _ -> Derived.Foreign.taken json) (Derived.read (Derived.Keyed.of_json Derived.Foreign.of_json) json));
           outcome = (match outcome with Ok _ -> Done | Error _ -> Failed);
         })
  in
  let feed () =
    let cursor, heard = person.heard ~after:0 in
    let last = List.filteri (fun at _ -> at >= List.length heard - Mcp_api.Listen.most) heard in
    Yojson.Safe.to_string (Mcp_api.Listen.answer ~cursor last)
  in
  let listened (listen : Mcp_api.Listen.t) =
    let deadline = Unix.gettimeofday () +. listen.wait in
    let rec poll after =
      let cursor, heard = person.heard ~after in
      Option.fold
        ~some:(fun answered -> Lwt.return answered)
        ~none:
          (match deadline -. Unix.gettimeofday () with
          | remaining when remaining <= 0. -> Lwt.return (Mcp_api.Listen.answer ~cursor [])
          | remaining ->
              let* moved = Lwt.pick [ Lwt.map (fun () -> `Moved) (person.later cursor); Lwt.map (fun () -> `Waited) (Lwt_unix.sleep remaining) ] in
              match moved with `Moved -> poll cursor | `Waited -> Lwt.return (Mcp_api.Listen.answer ~cursor []))
        (Mcp_api.Listen.kept listen ~cursor heard)
    in
    poll listen.after
  in
  match message with
  | Json_rpc.Notification _ | Refusal { id = Foreign `Null; _ } -> Lwt.return_none
  | Answer { id; _ } | Refusal { id; _ } -> Lwt.return_some (Json_rpc.refusal ~id ~code:(-32600) "The request names no method.")
  | Request { id; method_; params } -> (
      let respond result = Lwt.return_some (Json_rpc.answer ~id result) in
      let failed code text = Lwt.return_some (Json_rpc.refusal ~id ~code text) in
      let given of_json = Option.bind params (fun params -> Result.to_option (Derived.Foreign.read of_json params)) in
      let uri () = Option.bind (given document_of_json) (fun (document : document) -> document.uri) in
      match method_ with
      | "initialize" ->
          let initialize = given Mcp_wire.Initialize.of_json in
          Option.iter
            (fun name -> session.client <- name)
            (Option.bind (Option.bind initialize (fun (initialize : Mcp_wire.Initialize.t) -> initialize.client_info)) (fun (client : Mcp_wire.Info.t) ->
                 Derived.Words.spoken (Some client.name)));
          respond
            (Mcp_wire.Initialized.to_json
               {
                 protocol_version = Some (Option.value ~default:"2025-06-18" (Option.bind initialize (fun initialize -> initialize.protocol_version)));
                 capabilities =
                   Some
                     {
                       tools = Some { subscribe = None; list_changed = Some false };
                       resources = Some { subscribe = Some true; list_changed = Some false };
                       prompts = Some { subscribe = None; list_changed = Some false };
                     };
                 server_info = Some { name = "teaide"; version = Some "1" };
                 instructions =
                   Some
                     "TeaIDE: every call acts as the person you work for, with their rights. Read teaide://api/reference first; \
                      `listen` follows the room; the prompts are recipes (build_widget, listen_to_room, ask_person, share_agent).";
               })
      | "ping" -> respond (Yojson.Safe.to_basic Derived.no_fields)
      | "tools/list" ->
          respond
            (Mcp_wire.Tools.to_json
               {
                 tools =
                   List.map Mcp_api.Tool.listed Mcp_api.Tool.all
                   @ [ Mcp_api.Listen.listed ]
                   @ List.map Integration.Surface.listed (Integration.Surface.entries person.tools);
                 next_cursor = None;
               })
      | "tools/call" -> (
          let call = Option.value ~default:{ Mcp_wire.Call.name = None; arguments = None; meta = None } (given Mcp_wire.Call.of_json) in
          let refused text = Error (ran_to_json { ran with refused = Some text } :> Yojson.Safe.t) in
          let arguments =
            Option.fold ~none:(Ok Derived.no_fields)
              ~some:(fun arguments -> Result.map (fun _ -> Derived.Foreign.given arguments) (Derived.Foreign.read (Derived.Keyed.of_json Derived.Foreign.of_json) arguments))
              call.arguments
          in
          match (call.name, arguments) with
          | None, _ -> failed (-32602) "The call names no tool."
          | Some name, Error _ -> failed (-32602) ("The arguments of " ^ name ^ " are not an object.")
          | Some name, Ok arguments when name = Mcp_api.Listen.name ->
              Result.fold
                ~error:(fun refusal -> tool_result respond (refused (Mcp_api.Listen.explained refusal)))
                ~ok:(fun listen -> Lwt.bind (listened listen) (fun answered -> tool_result respond (Ok answered)))
                (Mcp_api.Listen.of_arguments arguments)
          | Some name, Ok arguments -> (
              match (Mcp_api.Tool.named name, Integration.Surface.called person.tools call) with
              | Some tool, _ -> (
                  match Mcp_api.Tool.command tool arguments with
                  | Ok command ->
                      let* ran_ = person.runs command in
                      tool_result respond
                        (Result.fold
                           ~ok:(fun replies -> Ok (ran_to_json { ran with replies = Some (List.map (fun reply -> Derived.Foreign.taken (Protocol.reply_to_json reply)) replies) } :> Yojson.Safe.t))
                           ~error:(fun problem -> Error (ran_to_json { ran with problem = Some (Foreign (Protocol.problem_to_json problem)) } :> Yojson.Safe.t))
                           ran_)
                  | Error (`Protocol fault) ->
                      tool_result respond
                        (Error (ran_to_json { ran with refused = Some ("the arguments are no " ^ tool.call.kind); fault = Some (Foreign (Protocol.fault_to_json fault)) } :> Yojson.Safe.t)))
              | None, Ok (entry, arguments) -> Lwt.bind (person.calls ~client:session.client entry arguments) (tool_result respond)
              | None, Error _ -> failed (-32602) ("TeaIDE has no tool " ^ name ^ ".")))
      | "resources/subscribe" -> (
          match uri () with
          | Some uri when uri = events ->
              session.subscription <- Subscribed;
              respond (Yojson.Safe.to_basic Derived.no_fields)
          | Some _ | None -> failed (-32602) ("Only " ^ events ^ " can be subscribed to."))
      | "resources/unsubscribe" ->
          session.subscription <- Unsubscribed;
          respond (Yojson.Safe.to_basic Derived.no_fields)
      | "prompts/list" -> respond (prompts_to_json { prompts = List.map (fun prompt -> Derived.Foreign.Foreign (Mcp_api.Prompt.listed prompt)) Mcp_api.Prompt.all })
      | "prompts/get" -> (
          let recipe = given recipe_of_json in
          match Option.bind recipe (fun (recipe : recipe) -> recipe.name) with
          | Some name ->
              Option.fold
                ~none:(failed (-32602) ("No prompt " ^ name ^ "."))
                ~some:(fun prompt ->
                  respond
                    (Mcp_api.Prompt.got prompt
                       (Option.fold ~none:[]
                          ~some:(fun (Derived.Keyed.Keyed given) ->
                            List.filter_map (fun (key, value) -> Option.map (fun text -> (key, text)) (Result.to_option (Derived.Foreign.read string_of_json value))) given)
                          (Option.bind recipe (fun (recipe : recipe) -> recipe.arguments)))))
                (Mcp_api.Prompt.named name)
          | None -> failed (-32602) "The request names no prompt.")
      | other ->
          Option.fold ~none:(failed (-32601) ("Method not found: " ^ other)) ~some:Lwt.return_some (documents ~feed resources message))
