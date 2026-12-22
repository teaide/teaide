open Jsonkit.Primitives

(** Why a JSON-RPC message gets no answer from a tool. *)
type fault =
  | Not_json of string  (** The line does not parse; the parser's report. *)
  | No_method  (** A request without a method. *)
  | Unknown_method of string
  | No_tool  (** A tool call that names no tool. *)
  | Unknown_tool of string

(** How a server runs tool calls: one after another, or each on its own thread so a slow call holds up no other. *)
type calls = Sequential | Concurrent

(** A message of JSON-RPC as a client sends it; one without an id waits for no answer. *)
type message = {
  id : Derived.Foreign.t option; [@option]
  meth : string option; [@key "method"] [@option]
  params : Derived.Foreign.t option; [@option]
}
[@@deriving of_json]

(** What a client says without waiting for an answer, where a server acts on it. *)
type notice = Cancelled [@name "notifications/cancelled"] [@@deriving of_json] [@@compact_variants]

(** Which request the client cancels. *)
type cancelled = { request : Derived.Foreign.t [@key "requestId"] } [@@deriving of_json]

type 'result answered = { jsonrpc : string; id : Derived.Foreign.t; result : 'result } [@@deriving to_json]

(** The fault for a program: a stable code and what it concerns. *)
type data = { code : string; id : string option } [@@deriving to_json]

type error = { code : int; message : string; data : data } [@@deriving to_json]
type refused = { jsonrpc : string; id : Derived.Foreign.t; error : error } [@@deriving to_json]

(** A result of MCP that says nothing. *)
type nothing = { meta : Derived.Foreign.t option [@key "_meta"] [@option] [@drop_default] } [@@deriving to_json]

type tools = { list_changed : bool option [@key "listChanged"] [@option] [@drop_default] } [@@deriving to_json]
type capabilities = { tools : tools } [@@deriving to_json]
type server = { name : string; version : string } [@@deriving to_json]

type initialized = { protocol_version : string; [@key "protocolVersion"] capabilities : capabilities; server_info : server [@key "serverInfo"] }
[@@deriving to_json]

type annotations = { read_only : bool [@key "readOnlyHint"] } [@@deriving to_json]

type offered = {
  output_schema : Derived.Foreign.t option; [@key "outputSchema"] [@option] [@drop_default]
  name : string;
  description : string;
  annotations : annotations;
  input_schema : Derived.Foreign.t; [@key "inputSchema"]
}
[@@deriving to_json]

type listed = { tools : offered list } [@@deriving to_json]

(** What a client says of a call beside its arguments: the trace it belongs to. *)
type meta = { traceparent : string option [@option] } [@@deriving of_json]

type call = { name : string option; [@option] arguments : Derived.Foreign.t option; [@option] meta : meta option [@key "_meta"] [@option] }
[@@deriving of_json]

type kind = Text [@name "text"] [@@deriving to_json] [@@compact_variants]
type content = { kind : kind; [@key "type"] text : string } [@@deriving to_json]

type 'structured called = {
  content : content list;
  structured : 'structured; [@key "structuredContent"]
  is_error : bool; [@key "isError"]
}
[@@deriving to_json]

type failed = { error : Derived.Foreign.t } [@@deriving to_json]

let serve ~name ~calls tools =
  Lifeline.held ();
  Traced.start ~server:name;
  let output = Mutex.create () in
  let said message =
    Mutex.protect output (fun () ->
        print_endline (Yojson.Basic.to_string message);
        flush stdout)
  in
  let respond id result_to_json result = said (answered_to_json result_to_json { jsonrpc = "2.0"; id; result }) in
  let failed id fault =
    let number, message, code, about =
      match fault with
      | Not_json report -> (-32700, "Parse error", "not_json", Some report)
      | No_method -> (-32600, "Invalid Request", "no_method", None)
      | Unknown_method meth -> (-32601, "Method not found", "unknown_method", Some meth)
      | No_tool -> (-32602, "Invalid params", "no_tool", None)
      | Unknown_tool tool -> (-32602, "Invalid params", "unknown_tool", Some tool)
    in
    said (refused_to_json { jsonrpc = "2.0"; id; error = { code = number; message; data = { code; id = about } } })
  in
  let listed =
    lazy
      {
        tools =
          List.map
            (fun (tool : Tool.t) ->
              let declared schema = Derived.Foreign.taken (Derived.declared schema) in
              {
                output_schema = Option.map declared tool.answer;
                name = tool.name;
                description = tool.about;
                annotations = { read_only = tool.access = Reads };
                input_schema = declared tool.schema;
              })
            tools;
      }
  in
  let called id params =
    match Option.map (fun params -> Derived.read call_of_json (Derived.Foreign.given params)) params with
    | None | Some (Error (`Derived _)) | Some (Ok { name = None; _ }) -> failed id No_tool
    | Some (Ok { name = Some wanted; arguments; meta }) -> (
        match List.find_opt (fun (tool : Tool.t) -> tool.name = wanted) tools with
        | None -> failed id (Unknown_tool wanted)
        | Some tool -> (
            let content text = [ { kind = Text; text } ] in
            match
              Traced.call ~server:name ~tool:tool.name
                ~within:(Option.bind meta (fun meta -> meta.traceparent))
                (fun () -> tool.run (Option.fold ~none:(nothing_to_json { meta = None } :> Yojson.Safe.t) ~some:Derived.Foreign.given arguments))
            with
            | Ok answer ->
                respond id
                  (called_to_json Derived.Foreign.to_json)
                  { content = content (Yojson.Basic.to_string answer); structured = Derived.Foreign.of_json answer; is_error = false }
            | Error failure ->
                respond id (called_to_json failed_to_json)
                  { content = content failure.text; structured = { error = Derived.Foreign.of_json (Tool.coded failure) }; is_error = true }))
  in
  let rec loop () =
    match In_channel.input_line stdin with
    | None -> ()
    | Some line ->
        (match Yojson.Safe.from_string line with
        | exception Yojson.Json_error report -> failed (Derived.Foreign.of_json `Null) (Not_json report)
        | json -> (
            match Derived.read message_of_json json with
            | Error (`Derived _) -> failed (Derived.Foreign.of_json `Null) No_method
            | Ok { id = None; meth; params } ->
                Option.iter
                  (fun meth ->
                    match (Derived.read notice_of_json (string_to_json meth :> Yojson.Safe.t), Option.map (fun params -> Derived.read cancelled_of_json (Derived.Foreign.given params)) params) with
                    | Ok Cancelled, Some (Ok { request }) -> Cancelling.cancelled request
                    | Ok Cancelled, (Some (Error (`Derived _)) | None) | Error (`Derived _), _ -> ())
                  meth
            | Ok { id = Some id; meth; params } -> (
                match meth with
                | Some "initialize" ->
                    respond id initialized_to_json
                      {
                        protocol_version = "2025-06-18";
                        capabilities = { tools = { list_changed = None } };
                        server_info = { name = "teaide-" ^ name; version = "0.1" };
                      }
                | Some "ping" -> respond id nothing_to_json { meta = None }
                | Some "tools/list" -> respond id listed_to_json (Lazy.force listed)
                | Some "tools/call" -> (
                    match calls with Sequential -> called id params | Concurrent -> ignore (Thread.create (fun () -> Cancelling.within id (fun () -> called id params)) ()))
                | Some other -> failed id (Unknown_method other)
                | None -> failed id No_method)));
        loop ()
  in
  loop ()
