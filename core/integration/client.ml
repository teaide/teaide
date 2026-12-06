type value = Plain of string | Hidden of string

type endpoint =
  | Process of { command : string; args : string list; env : (string * value) list; withheld : string list; cwd : string; path : string list }
  | Streamable of { url : string; bearer : string option }
  | Events of { url : string; bearer : string option }

type access = Reads | Changes
type tool = { name : string; about : string; access : access; schema : Yojson.Safe.t; answer : Schema.t option }

type error =
  | Missing_program of string
  | Closed
  | Silent
  | Unauthorized of Oauth.challenge
  | Forbidden
  | Status of int
  | Malformed
  | Server of { code : int; message : string }
  | No_endpoint
  | Tool_failed of { text : string; error : Yojson.Safe.t }
  | Exited of { code : int; said : string }

(** Answers awaited, by request id. *)
type waiting = (int, Yojson.Safe.t Lwt.u) Hashtbl.t

(** How requests reach the server. *)
type channel =
  | Pipe of { process : Lwt_process.process_full; waiting : waiting; finished : error Lwt.t }
  | Post of { url : string; bearer : string option; session : string option ref; version : string ref }
  | Stream of { stream : Http.stream; post : string; bearer : string option; waiting : waiting }

type t = { channel : channel; next : int ref }

let json_of_error error =
  let tagged tag fields = `Assoc (("error", `String tag) :: fields) in
  match error with
  | Missing_program program -> tagged "missing_program" [ ("program", `String program) ]
  | Closed -> tagged "closed" []
  | Silent -> tagged "silent" []
  | Unauthorized { metadata; scope } ->
      tagged "unauthorized"
        [
          ("resource_metadata", Option.fold ~none:`Null ~some:(fun url -> `String url) metadata);
          ("scope", Option.fold ~none:`Null ~some:(fun scope -> `String scope) scope);
        ]
  | Forbidden -> tagged "forbidden" []
  | Status status -> tagged "status" [ ("status", `Int status) ]
  | Malformed -> tagged "malformed" []
  | Server { code; message } -> tagged "server" [ ("code", `Int code); ("message", `String message) ]
  | No_endpoint -> tagged "no_endpoint" []
  | Tool_failed { text; error } -> tagged "tool_failed" [ ("text", `String text); ("detail", error) ]
  | Exited { code; said } -> tagged "exited" [ ("code", `Int code); ("said", `String said) ]

let field key = function `Assoc fields -> List.assoc_opt key fields | _ -> None
let authorization bearer = Option.fold ~none:[] ~some:(fun token -> [ "Authorization: Bearer " ^ token ]) bearer

let refused (response : Http.response) =
  match response.status with
  | 401 -> `Client (Unauthorized (Oauth.challenge (Http.header response "www-authenticate")))
  | 403 -> `Client Forbidden
  | status -> `Client (Status status)

let dispatch waiting text =
  match Yojson.Safe.from_string text with
  | exception Yojson.Json_error _ -> ()
  | json ->
      Option.iter
        (fun id ->
          Option.iter
            (fun resolver ->
              Hashtbl.remove waiting id;
              Lwt.wakeup_later resolver json)
            (Hashtbl.find_opt waiting id))
        (match field "id" json with Some (`Int id) -> Some id | _ -> None)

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

let request t meth params =
  incr t.next;
  let id = !(t.next) in
  let awaited waiting send =
    let reply, resolver = Lwt.wait () in
    Hashtbl.replace waiting id resolver;
    Lwt.catch
      (fun () ->
        Lwt.bind (send ()) (function
          | Error _ as failed ->
              Hashtbl.remove waiting id;
              Lwt.return failed
          | Ok () ->
              Lwt.pick
                [
                  Lwt.map Result.ok reply;
                  Lwt.map
                    (fun () ->
                      Hashtbl.remove waiting id;
                      Error (`Client Silent))
                    (Lwt_unix.sleep 30.);
                ]))
      (fun _ ->
        Hashtbl.remove waiting id;
        Lwt.return_error (`Client Closed))
  in
  let message =
    Yojson.Safe.to_string (`Assoc [ ("jsonrpc", `String "2.0"); ("id", `Int id); ("method", `String meth); ("params", params) ])
  in
  let answered json =
    match (field "error" json, field "result" json) with
    | Some error, _ ->
        Error
          (`Client
            (Server
               {
                 code = (match field "code" error with Some (`Int code) -> code | _ -> 0);
                 message = (match field "message" error with Some (`String message) -> message | _ -> "");
               }))
    | None, Some result -> Ok result
    | None, None -> Error (`Client Malformed)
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
             | 200 ->
                 let bodies =
                   match Http.header response "content-type" with
                   | Some kind when String.starts_with ~prefix:"text/event-stream" kind ->
                       List.map snd (fst (events (response.body ^ "\n\n")))
                   | Some _ | None -> [ response.body ]
                 in
                 Option.fold ~none:(Error (`Client Malformed)) ~some:answered
                   (List.find_map
                      (fun body ->
                        match Yojson.Safe.from_string body with
                        | exception Yojson.Json_error _ -> None
                        | json -> ( match field "id" json with Some (`Int answered) when answered = id -> Some json | _ -> None))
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
                    | 200 | 202 | 204 ->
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
    let pending = List.of_seq (Hashtbl.to_seq_values waiting) in
    Hashtbl.reset waiting;
    List.iter (fun resolver -> Lwt.wakeup_later_exn resolver Exit) pending
  in
  let notify t meth =
    let message = Yojson.Safe.to_string (`Assoc [ ("jsonrpc", `String "2.0"); ("method", `String meth) ]) in
    let posted url headers = Lwt.map ignore (Http.request ~headers:("Content-Type: application/json" :: headers) ~body:message Api.Post url) in
    match t.channel with
    | Pipe { process; _ } -> Lwt.catch (fun () -> Lwt_io.write_line process#stdin message) (fun _ -> Lwt.return_unit)
    | Post { url; bearer; session; version } ->
        posted url
          ([ "Accept: application/json, text/event-stream"; "MCP-Protocol-Version: " ^ !version ]
          @ authorization bearer
          @ Option.fold ~none:[] ~some:(fun id -> [ "Mcp-Session-Id: " ^ id ]) !session)
    | Stream { post; bearer; _ } -> posted post (authorization bearer)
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
            let waiting = Hashtbl.create 8 and tail = ref "" in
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
                          let code = match status with Unix.WEXITED code -> code | Unix.WSIGNALED signal | Unix.WSTOPPED signal -> 128 + abs signal in
                          Exited { code; said = blanked (String.trim !tail) })
                        (Lwt.catch (fun () -> process#status) (fun _ -> Lwt.return (Unix.WEXITED (-1))))))
            in
            Lwt.return_ok (Pipe { process; waiting; finished }))
    | Events { url; bearer } ->
        let waiting = Hashtbl.create 8 and pending = ref "" in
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
                    match response.status with 200 -> Error (`Client Closed) | _ -> Error (refused response)))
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
       request t "initialize"
         (`Assoc
            [
              ("protocolVersion", `String "2025-06-18");
              ("capabilities", `Assoc []);
              ("clientInfo", `Assoc [ ("name", `String "teaide"); ("version", `String "0.1") ]);
            ])
     in
     (match (channel, field "protocolVersion" initialized) with
     | Post { version; _ }, Some (`String agreed) -> version := agreed
     | (Pipe _ | Post _ | Stream _), _ -> ());
     let* () = Lwt.map Result.ok (notify t "notifications/initialized") in
     let rec listed cursor acc =
       let* page = request t "tools/list" (`Assoc (Option.fold ~none:[] ~some:(fun cursor -> [ ("cursor", `String cursor) ]) cursor)) in
       let text key json = match field key json with Some (`String text) -> text | _ -> "" in
       let tools =
         List.map
           (fun json ->
             {
               name = text "name" json;
               about = text "description" json;
               access =
                 (match Option.bind (field "annotations" json) (field "readOnlyHint") with Some (`Bool true) -> Reads | _ -> Changes);
               schema = Option.value ~default:`Null (field "inputSchema" json);
               answer = Option.map Schema.of_json (field "outputSchema" json);
             })
           (match field "tools" page with Some (`List tools) -> tools | _ -> [])
       in
       match field "nextCursor" page with
       | Some (`String next) when List.length acc < 1000 -> listed (Some next) (acc @ tools)
       | _ -> Lwt.return_ok (acc @ tools)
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

let call t tool arguments =
  let meta = `Assoc [ ("traceparent", `String (Telemetry.Context.traceparent (Telemetry.Context.current ()))) ] in
  Lwt_result.bind (request t "tools/call" (`Assoc [ ("name", `String tool); ("arguments", arguments); ("_meta", meta) ])) (fun result ->
      let texts =
        List.filter_map
          (fun part -> match field "text" part with Some (`String text) -> Some text | _ -> None)
          (match field "content" result with Some (`List parts) -> parts | _ -> [])
      in
      let text = String.concat "\n" texts in
      let resources =
        List.filter_map
          (fun part ->
            match (field "type" part, field "resource" part) with
            | Some (`String "resource"), Some (`Assoc fields) ->
                Some (`Assoc (List.filter (fun (key, _) -> List.mem key [ "uri"; "mimeType"; "text" ]) fields))
            | _ -> None)
          (match field "content" result with Some (`List parts) -> parts | _ -> [])
      in
      let images =
        List.filter_map
          (fun part ->
            match (field "type" part, field "data" part, field "mimeType" part) with
            | Some (`String "image"), Some (`String data), Some (`String kind) -> Some (`Assoc [ ("mimeType", `String kind); ("data", `String data) ])
            | _ -> None)
          (match field "content" result with Some (`List parts) -> parts | _ -> [])
      in
      let attached key items answer =
        match (items, answer) with
        | [], answer -> answer
        | _, `Assoc fields -> `Assoc (List.remove_assoc key fields @ [ (key, `List items) ])
        | _, `String said -> `Assoc [ ("text", `String said); (key, `List items) ]
        | _, other -> `Assoc [ ("answer", other); (key, `List items) ]
      in
      let with_resources answer = attached "images" images (attached "resources" resources answer) in
      Lwt.return
        (match (field "isError" result, field "structuredContent" result) with
        | Some (`Bool true), structured ->
            Error (`Client (Tool_failed { text; error = Option.value ~default:`Null (Option.bind structured (field "error")) }))
        | _, Some (`Assoc _ as structured) -> Ok (with_resources structured)
        | _ -> (
            match Yojson.Safe.from_string text with
            | json -> Ok (with_resources json)
            | exception Yojson.Json_error _ -> (
                match List.map Yojson.Safe.from_string texts with
                | _ :: _ :: _ as rows -> Ok (with_resources (`List rows))
                | _ | (exception Yojson.Json_error _) -> Ok (with_resources (`String text))))))
