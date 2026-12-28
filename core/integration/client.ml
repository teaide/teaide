open Jsonkit.Primitives

type value = Plain of string | Hidden of string

type endpoint =
  | Process of { command : string; args : string list; env : (string * value) list; withheld : string list; cwd : string; path : string list }
  | Streamable of { url : string; bearer : string option }
  | Events of { url : string; bearer : string option }

type access = Reads | Changes
type tool = { name : string; about : string; access : access; schema : Yojson.Safe.t; answer : Schema.t option }

type error =
  | Missing_program of string [@name "missing_program"]
  | Closed [@name "closed"]
  | Silent [@name "silent"]
  | Unauthorized of Oauth.challenge [@name "unauthorized"]
  | Forbidden [@name "forbidden"]
  | Status of int [@name "status"]
  | Malformed [@name "malformed"]
  | Server of { code : int; message : string } [@name "server"]
  | No_endpoint [@name "no_endpoint"]
  | Tool_failed of { text : string; error : Protocol.Json.t [@key "detail"] } [@name "tool_failed"]
  | Exited of { code : int; said : string } [@name "exited"]
[@@deriving to_json] [@@compact_variants]

(** Answers awaited, by request id. *)
type hearing =
  | Listening of (int, Json_rpc.t Lwt.u) Hashtbl.t  (** The requests sent, by id. *)
  | Over  (** Nothing more comes from the server. *)

type waiting = { mutable hearing : hearing }

(** How requests reach the server. *)
type channel =
  | Pipe of { process : Lwt_process.process_full; waiting : waiting; finished : error Lwt.t }
  | Post of { url : string; bearer : string option; session : string option ref; version : string ref }
  | Stream of { stream : Http.stream; post : string; bearer : string option; waiting : waiting }

type t = { channel : channel; next : int ref }

let authorization bearer = Option.fold ~none:[] ~some:(fun token -> [ "Authorization: Bearer " ^ token ]) bearer

let refused (response : Http.response) =
  match response.status with
  | Named Unauthorized -> `Client (Unauthorized (Oauth.challenge (Http.header response "www-authenticate")))
  | Named Forbidden -> `Client Forbidden
  | status -> `Client (Status (Status.code status))

let answering = function Json_rpc.Answer { id = Foreign (`Int id); _ } | Refusal { id = Foreign (`Int id); _ } -> Some id | Answer _ | Refusal _ | Request _ | Notification _ -> None

let dispatch waiting text =
  Option.iter
    (fun message ->
      Option.iter
        (fun id ->
          Option.iter
            (fun (table, resolver) ->
              Hashtbl.remove table id;
              Lwt.wakeup_later resolver message)
            (match waiting.hearing with
            | Over -> None
            | Listening table -> Option.map (fun resolver -> (table, resolver)) (Hashtbl.find_opt table id)))
        (answering message))
    (Json_rpc.parsed text)

let events text =
  let text = String.concat "" (String.split_on_char '\r' text) in
  let rec last i = if i < 1 then None else if text.[i] = '\n' && text.[i - 1] = '\n' then Some i else last (i - 1) in
  match last (String.length text - 1) with
  | None -> ([], text)
  | Some at ->
      let emitted parsed (kind, data) = match data with [] -> parsed | _ -> (kind, String.concat "\n" (List.rev data)) :: parsed in
      let after prefix line =
        let rest = String.sub line (String.length prefix) (String.length line - String.length prefix) in
        if String.starts_with ~prefix:" " rest then String.sub rest 1 (String.length rest - 1) else rest
      in
      let parsed, current =
        List.fold_left
          (fun (parsed, ((kind, data) as current)) line ->
            if line = "" then (emitted parsed current, ("message", []))
            else if String.starts_with ~prefix:"event:" line then (parsed, (after "event:" line, data))
            else if String.starts_with ~prefix:"data:" line then (parsed, (kind, after "data:" line :: data))
            else (parsed, current))
          ([], ("message", []))
          (String.split_on_char '\n' (String.sub text 0 at))
      in
      (List.rev (emitted parsed current), String.sub text (at + 1) (String.length text - at - 1))

let notify ?params t meth =
  let message = Yojson.Basic.to_string (Json_rpc.to_json Versioned (Json_rpc.notification ?params meth)) in
  let posted url headers = Lwt.map ignore (Http.request ~headers:("Content-Type: application/json" :: headers) ~body:message Api.Post url) in
  match t.channel with
  | Pipe { process; _ } -> Lwt.catch (fun () -> Lwt_io.write_line process#stdin message) (fun _ -> Lwt.return_unit)
  | Post { url; bearer; session; version } ->
      posted url
        ([ "Accept: application/json, text/event-stream"; "MCP-Protocol-Version: " ^ !version ]
        @ authorization bearer
        @ Option.fold ~none:[] ~some:(fun id -> [ "Mcp-Session-Id: " ^ id ]) !session)
  | Stream { post; bearer; _ } -> posted post (authorization bearer)

(** The request a client no longer waits for, as [notifications/cancelled] names it. *)
type cancelled = { request : int [@key "requestId"] } [@@deriving to_json]

(** How long an answer is awaited: a while, or for as long as the server answers a ping. *)
type patience = Briefly | While_alive

let rec request t patience meth params =
  incr t.next;
  let id = !(t.next) in
  let listened table send =
    let reply, resolver = Lwt.wait () in
    Hashtbl.replace table id resolver;
    Lwt.catch
      (fun () ->
        Lwt.bind (send ()) (function
          | Error _ as failed ->
              Hashtbl.remove table id;
              Lwt.return failed
          | Ok () ->
              let rec settled () =
                Lwt.bind
                  (Lwt.pick
                     [
                       Lwt.map (fun message -> `Answered message) (Lwt.protected reply);
                       Lwt.bind (Duration.sleep (Duration.of_seconds 30.)) (fun () ->
                           match patience with
                           | Briefly -> Lwt.return `Silent
                           | While_alive ->
                               Lwt.map
                                 (function Ok _ | Error (`Client (Server _)) -> `Working | Error _ -> `Silent)
                                 (request t Briefly "ping" (Yojson.Safe.to_basic Derived.no_fields)));
                     ])
                  (function
                    | `Answered message -> Lwt.return_ok message
                    | `Working -> settled ()
                    | `Silent ->
                        Hashtbl.remove table id;
                        Lwt.return_error (`Client Silent))
              in
              settled ()))
      (fun problem ->
        Hashtbl.remove table id;
        (match problem with
        | Lwt.Canceled -> Lwt.async (fun () -> notify ~params:(cancelled_to_json { request = id }) t "notifications/cancelled")
        | _ -> ());
        Lwt.return_error (`Client Closed))
  in
  let awaited waiting send = match waiting.hearing with Over -> Lwt.return_error (`Client Closed) | Listening table -> listened table send in
  let message = Yojson.Basic.to_string (Json_rpc.to_json Versioned (Json_rpc.request ~id ~params meth)) in
  let answered = function
    | Json_rpc.Refusal { fault; _ } -> Error (`Client (Server { code = Option.value ~default:0 fault.code; message = Option.value ~default:"" fault.message }))
    | Answer { result; _ } -> Ok result
    | Request _ | Notification _ -> Error (`Client Malformed)
  in
  match t.channel with
  | Pipe { process; waiting; _ } ->
      Lwt.map (Fun.flip Result.bind answered)
        (awaited waiting (fun () -> Lwt.map Result.ok (Lwt_io.write_line process#stdin message)))
  | Post { url; bearer; session; version } ->
      Lwt.map
        (Fun.flip Result.bind (fun (response : Http.response) ->
             Option.iter (fun id -> session := Some id) (Http.header response "mcp-session-id");
             match response.status with
             | Named Success ->
                 let bodies =
                   match Http.header response "content-type" with
                   | Some kind when String.starts_with ~prefix:"text/event-stream" kind ->
                       List.map snd (fst (events (response.body ^ "\n\n")))
                   | Some _ | None -> [ response.body ]
                 in
                 Option.fold ~none:(Error (`Client Malformed)) ~some:answered
                   (List.find_map
                      (fun body ->
                        Option.bind (Json_rpc.parsed body) (fun message ->
                            Option.bind (answering message) (fun answered -> match answered = id with true -> Some message | false -> None)))
                      bodies)
             | _ -> Error (refused response)))
        (Http.request
           ~headers:
             ([ "Content-Type: application/json"; "Accept: application/json, text/event-stream"; "MCP-Protocol-Version: " ^ !version ]
             @ authorization bearer
             @ Option.fold ~none:[] ~some:(fun id -> [ "Mcp-Session-Id: " ^ id ]) !session)
           ~body:message Api.Post url)
  | Stream { post; bearer; waiting; _ } ->
      Lwt.map (Fun.flip Result.bind answered)
        (awaited waiting (fun () ->
             Lwt.map
               (Fun.flip Result.bind (fun (response : Http.response) ->
                    match response.status with
                    | Named (Success | Accepted | No_content) ->
                        dispatch waiting response.body;
                        Ok ()
                    | _ -> Error (refused response)))
               (Http.request ~headers:("Content-Type: application/json" :: authorization bearer) ~body:message Api.Post post)))

let close t =
  match t.channel with
  | Pipe { process; _ } ->
      Lwt.catch
        (fun () ->
          process#terminate;
          Lwt.map ignore process#close)
        (fun _ -> Lwt.return_unit)
  | Post _ -> Lwt.return_unit
  | Stream { stream; _ } ->
      Http.stop stream;
      Lwt.return_unit

let connect endpoint =
  let ended waiting =
    let pending = match waiting.hearing with Over -> [] | Listening table -> List.of_seq (Hashtbl.to_seq_values table) in
    waiting.hearing <- Over;
    List.iter (fun resolver -> Lwt.wakeup_later_exn resolver Exit) pending
  in
  let open Lwt_result.Syntax in
  let* channel =
    match endpoint with
    | Streamable { url; bearer } -> Lwt.return_ok (Post { url; bearer; session = ref None; version = ref "2025-06-18" })
    | Process { command; args; env; withheld; cwd; path } -> (
        let found =
          if String.contains command '/' then Some command
          else
            List.find_map
              (fun dir ->
                let candidate = Filename.concat dir command in
                if Sys.file_exists candidate then Some candidate else None)
              (path @ String.split_on_char ':' (Option.value ~default:"" (Sys.getenv_opt "PATH")))
        in
        match found with
        | None -> Lwt.return_error (`Client (Missing_program command))
        | Some program ->
            let given = List.map fst env in
            let environment =
              Array.append
                (Array.of_list
                   (List.filter
                      (fun binding ->
                        let name = Option.fold ~none:binding ~some:(fun at -> String.sub binding 0 at) (String.index_opt binding '=') in
                        not (List.mem name given || List.mem name withheld))
                      (Array.to_list (Unix.environment ()))))
                (Array.of_list (List.map (fun (key, (Plain value | Hidden value)) -> key ^ "=" ^ value) env))
            in
            let process = Lwt_process.open_process_full ~cwd ~env:environment (program, Array.of_list (command :: args)) in
            let waiting = { hearing = Listening (Hashtbl.create 8) } and tail = ref "" in
            let rec read () =
              Lwt.bind (Lwt_io.read_line_opt process#stdout) (function
                | None -> Lwt.return_unit
                | Some line ->
                    dispatch waiting line;
                    read ())
            in
            let rec heard () =
              Lwt.bind (Lwt_io.read ~count:1024 process#stderr) (function
                | "" -> Lwt.return_unit
                | chunk ->
                    let joined = !tail ^ chunk in
                    tail := if String.length joined > 2048 then String.sub joined (String.length joined - 2048) 2048 else joined;
                    heard ())
            in
            let hidden = List.filter_map (function _, Hidden value when String.length value >= 4 -> Some value | _, (Hidden _ | Plain _) -> None) env in
            let blanked text =
              List.fold_left
                (fun text secret ->
                  let n = String.length secret in
                  let buffer = Buffer.create (String.length text) in
                  let rec copy i =
                    if i > String.length text - n then Buffer.add_string buffer (String.sub text i (String.length text - i))
                    else if String.sub text i n = secret then begin
                      Buffer.add_string buffer "[secret]";
                      copy (i + n)
                    end
                    else begin
                      Buffer.add_char buffer text.[i];
                      copy (i + 1)
                    end
                  in
                  copy 0;
                  Buffer.contents buffer)
                text hidden
            in
            let drained = Lwt.catch heard (fun _ -> Lwt.return_unit) in
            let finished =
              Lwt.bind (Lwt.finalize (fun () -> Lwt.catch read (fun _ -> Lwt.return_unit)) (fun () -> Lwt.return (ended waiting))) (fun () ->
                  Lwt.bind (Lwt.choose [ drained; Lwt_unix.sleep 2. ]) (fun () ->
                      Lwt.map
                        (fun status ->
                          Exited { code = Exit_status.code (Exit_status.of_unix status); said = blanked (String.trim !tail) })
                        (Lwt.catch (fun () -> process#status) (fun _ -> Lwt.return (Unix.WEXITED (-1))))))
            in
            Lwt.return_ok (Pipe { process; waiting; finished }))
    | Events { url; bearer } ->
        let waiting = { hearing = Listening (Hashtbl.create 8) } and pending = ref "" in
        let posted, found = Lwt.wait () in
        let resolved target =
          let n = String.length url in
          let rec scheme i = if i + 3 > n then 0 else if String.sub url i 3 = "://" then i + 3 else scheme (i + 1) in
          let origin = String.sub url 0 (Option.value ~default:n (String.index_from_opt url (scheme 0) '/')) in
          if String.starts_with ~prefix:"http://" target || String.starts_with ~prefix:"https://" target then target
          else if String.starts_with ~prefix:"/" target then origin ^ target
          else origin ^ "/" ^ target
        in
        let stream =
          Http.stream ~headers:("Accept: text/event-stream" :: authorization bearer) url (fun chunk ->
              let parsed, rest = events (!pending ^ chunk) in
              pending := rest;
              List.iter
                (fun (kind, data) ->
                  match (kind, Lwt.state posted) with
                  | "endpoint", Lwt.Sleep -> Lwt.wakeup_later found (resolved (String.trim data))
                  | "endpoint", (Lwt.Return _ | Lwt.Fail _) -> ()
                  | _ -> dispatch waiting data)
                parsed)
        in
        Lwt.pick
          [
            Lwt.map (fun post -> Ok (Stream { stream; post; bearer; waiting })) posted;
            Lwt.map
              (fun result ->
                ended waiting;
                Result.bind result (fun (response : Http.response) ->
                    match response.status with Named Success -> Error (`Client Closed) | _ -> Error (refused response)))
              (Http.finished stream);
            Lwt.map
              (fun () ->
                Http.stop stream;
                Error (`Client No_endpoint))
              (Lwt_unix.sleep 20.);
          ]
  in
  let t = { channel; next = ref 0 } in
  Lwt.bind
    (let* initialized =
       request t Briefly "initialize"
         (Mcp_wire.Initialize.to_json
            {
              protocol_version = Some "2025-06-18";
              capabilities = Some { tools = None; resources = None; prompts = None };
              client_info = Some { name = "teaide"; version = Some "0.1" };
            })
     in
     (match (channel, Result.to_option (Derived.Foreign.read Mcp_wire.Initialized.of_json initialized)) with
     | Post { version; _ }, Some { protocol_version = Some agreed; _ } -> version := agreed
     | (Pipe _ | Post _ | Stream _), _ -> ());
     let* () = Lwt.map Result.ok (notify t "notifications/initialized") in
     let rec listed cursor acc =
       let* page = request t Briefly "tools/list" (Mcp_wire.Page.to_json { cursor }) in
       let { Mcp_wire.Tools.tools; next_cursor } = Result.value ~default:{ Mcp_wire.Tools.tools = []; next_cursor = None } (Derived.Foreign.read Mcp_wire.Tools.of_json page) in
       let tools =
         List.map
           (fun (tool : Mcp_wire.Tool.t) ->
             {
               name = tool.name;
               about = Option.value ~default:"" tool.description;
               access = (match Option.bind tool.annotations (fun annotations -> annotations.read_only_hint) with Some true -> Reads | Some false | None -> Changes);
               schema = Option.fold ~none:`Null ~some:Derived.Foreign.given tool.input_schema;
               answer = Option.map (fun schema -> Schema.of_json (Derived.Foreign.given schema)) tool.output_schema;
             })
           tools
       in
       match next_cursor with
       | Some next when List.length acc < 1000 -> listed (Some next) (acc @ tools)
       | Some _ | None -> Lwt.return_ok (acc @ tools)
     in
     listed None [])
    (function
      | Ok tools -> Lwt.return_ok (t, tools)
      | Error (`Client (Closed | Silent)) as failed -> (
          match channel with
          | Pipe { finished; _ } ->
              Lwt.bind (Lwt.choose [ Lwt.map (fun exited -> Error (`Client exited)) finished; Lwt.map (fun () -> failed) (Lwt_unix.sleep 3.) ]) (fun settled ->
                  Lwt.map (fun () -> settled) (close t))
          | Post _ | Stream _ -> Lwt.map (fun () -> failed) (close t))
      | Error _ as failed -> Lwt.map (fun () -> failed) (close t))

let ended t = match t.channel with Pipe { finished; _ } -> finished | Post _ | Stream _ -> fst (Lwt.wait ())

(** An image a tool answered, as the answer carries it. *)
type image = { mime_type : string; [@key "mimeType"] data : string } [@@deriving to_json]

(** What a tool answered beside its resources and images, where it is no object. *)
type attached = {
  text : string option; [@option] [@drop_default]
  answer : Derived.Foreign.t option; [@option] [@drop_default]
  resources : Mcp_wire.Part.resource list option; [@option] [@drop_default]
  images : image list option; [@option] [@drop_default]
}
[@@deriving to_json]

(** What a failed tool's structured content says went wrong. *)
type failure = { error : Derived.Foreign.t [@default Derived.Foreign.Foreign `Null] } [@@deriving of_json]

let call t tool arguments =
  let meta = { Mcp_wire.Call.traceparent = Telemetry.Context.traceparent (Telemetry.Context.current ()) } in
  Lwt_result.bind
    (request t While_alive "tools/call" (Mcp_wire.Call.to_json { name = Some tool; arguments = Some (Derived.Foreign.taken arguments); meta = Some meta }))
    (fun result ->
      let called = Result.value ~default:{ Mcp_wire.Called.content = []; structured = None; outcome = Done } (Derived.Foreign.read Mcp_wire.Called.of_json result) in
      let texts = List.filter_map (function Mcp_wire.Part.Text text -> Some text | Image _ | Resource _ -> None) called.content in
      let text = String.concat "\n" texts in
      let resources = List.filter_map (function Mcp_wire.Part.Resource resource -> Some resource | Text _ | Image _ -> None) called.content in
      let images = List.filter_map (function Mcp_wire.Part.Image { mime_type; data } -> Some { mime_type; data } | Text _ | Resource _ -> None) called.content in
      let some = function [] -> None | items -> Some items in
      let fields json = Result.to_option (Derived.read (Derived.Keyed.of_json Derived.Foreign.of_json) json) in
      let with_resources answer =
        match (resources, images, fields answer) with
        | [], [], _ -> answer
        | _, _, Some _ ->
            Derived.merged
              ~own:(List.concat [ Option.fold ~none:[] ~some:(fun _ -> [ "resources" ]) (some resources); Option.fold ~none:[] ~some:(fun _ -> [ "images" ]) (some images) ])
              (attached_to_json { text = None; answer = None; resources = some resources; images = some images })
              answer
        | _, _, None ->
            let text, answer = match answer with `String said -> (Some said, None) | other -> (None, Some (Derived.Foreign.taken other)) in
            (attached_to_json { text; answer; resources = some resources; images = some images } :> Yojson.Safe.t)
      in
      Lwt.return
        (match (called.outcome, Option.bind called.structured (fun structured -> Option.map (fun _ -> Derived.Foreign.given structured) (fields (Derived.Foreign.given structured)))) with
        | Failed, _ ->
            let error =
              Option.fold ~none:`Null
                ~some:(fun structured -> Result.fold ~ok:(fun (failure : failure) -> Derived.Foreign.given failure.error) ~error:(fun _ -> `Null) (Derived.Foreign.read failure_of_json structured))
                called.structured
            in
            Error (`Client (Tool_failed { text; error }))
        | Done, Some structured -> Ok (with_resources structured)
        | Done, None -> (
            match Yojson.Safe.from_string text with
            | json -> Ok (with_resources json)
            | exception Yojson.Json_error _ -> (
                match List.map Yojson.Safe.from_string texts with
                | _ :: _ :: _ as rows -> Ok (with_resources (`List rows))
                | _ | (exception Yojson.Json_error _) -> Ok (with_resources (`String text))))))
