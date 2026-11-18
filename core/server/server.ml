type commands = {
  handle : reply:(Protocol.reply -> unit Lwt.t) -> Protocol.command -> unit Lwt.t;
  watch : sources:string list -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
}
type started = { url : string; origin : string; stopped : unit Lwt.t }

(** The launch secret; a socket that does not present it is refused. *)
module Token : sig
  type t

  val fresh : unit -> t
  val to_string : t -> string
  val matches : t -> string -> t option
end = struct
  type t = string

  let fresh () =
    In_channel.with_open_bin "/dev/urandom" (fun channel ->
        Option.get (In_channel.really_input_string channel 32))
    |> String.to_seq
    |> Seq.map (fun c -> Printf.sprintf "%02x" (Char.code c))
    |> List.of_seq |> String.concat ""

  let to_string t = t
  let matches t candidate = if Eqaf.equal t candidate then Some t else None
end

(** A GET or POST request line and its headers, names lowercased. *)
module Request : sig
  (** What a request does: fetch, or post a body. *)
  type verb = Get | Post of string

  type t = private {
    verb : verb;
    path : string;
    query : (string * string) list;
    headers : (string * string) list;
  }

  val read : Lwt_io.input_channel -> t option Lwt.t
end = struct
  type verb = Get | Post of string

  type t = {
    verb : verb;
    path : string;
    query : (string * string) list;
    headers : (string * string) list;
  }

  let read input =
    let split on text =
      Option.map
        (fun at -> (String.sub text 0 at, String.sub text (at + 1) (String.length text - at - 1)))
        (String.index_opt text on)
    in
    let rec headers acc count =
      if count > 64 then Lwt.return_none
      else
        Lwt.bind (Lwt_io.read_line_opt input) (fun line ->
            match Option.map String.trim line with
            | None -> Lwt.return_none
            | Some "" -> Lwt.return_some (List.rev acc)
            | Some line ->
                headers
                  (Option.fold ~none:acc
                     ~some:(fun (name, value) ->
                       (String.lowercase_ascii name, String.trim value) :: acc)
                     (split ':' line))
                  (count + 1))
    in
    Lwt.bind (Lwt_io.read_line_opt input) (fun line ->
        match Option.map (fun line -> String.split_on_char ' ' (String.trim line)) line with
        | Some [ ("GET" | "POST") as method_; target; _ ] ->
            Lwt.bind (headers [] 0) (function
              | None -> Lwt.return_none
              | Some headers -> (
                  let path, query =
                    Option.fold ~none:(target, "")
                      ~some:(fun pair -> pair)
                      (split '?' target)
                  in
                  let request verb =
                    Some
                      {
                        verb;
                        path;
                        query =
                          String.split_on_char '&' query |> List.filter_map (split '=');
                        headers;
                      }
                  in
                  match (method_, Option.bind (List.assoc_opt "content-length" headers) int_of_string_opt) with
                  | "POST", Some length when length >= 0 && length <= 16 * 1024 * 1024 ->
                      let body = Bytes.create length in
                      Lwt.map (fun () -> request (Post (Bytes.to_string body))) (Lwt_io.read_into_exactly input body 0 length)
                  | "POST", _ -> Lwt.return_none
                  | _ -> Lwt.return (request Get)))
        | Some _ | None -> Lwt.return_none)
end

(** A WebSocket upgrade that passed the origin and token checks. *)
module Upgrade : sig
  type t = private { key : string; accept : string }
  type refusal = Not_websocket | Wrong_origin | Wrong_token

  val admit :
    origin:(string -> string option) -> token:(string -> unit option) -> Request.t -> (t, [> `Upgrade of refusal ]) result
end = struct
  type t = { key : string; accept : string }
  type refusal = Not_websocket | Wrong_origin | Wrong_token

  let admit ~origin ~token (request : Request.t) =
    let header name = List.assoc_opt name request.headers in
    match
      ( header "sec-websocket-key",
        Option.bind (header "origin") origin,
        Option.bind (List.assoc_opt "token" request.query) token )
    with
    | Some key, Some _, Some _ ->
        Ok
          {
            key;
            accept =
              Digestif.SHA1.(
                to_raw_string (digest_string (key ^ "258EAFA5-E914-47DA-95CA-C5AB0DC85B11")))
              |> Base64.encode_exn;
          }
    | Some _, None, _ -> Error (`Upgrade Wrong_origin)
    | Some _, Some _, None -> Error (`Upgrade Wrong_token)
    | None, _, _ -> Error (`Upgrade Not_websocket)
end

(** WebSocket frames: server frames out, client frames in. *)
module Frame : sig
  type incoming = Text of string | Close | Ignored

  val read : Lwt_io.input_channel -> incoming Lwt.t
  val text : string -> string
  val close : string
end = struct
  type incoming = Text of string | Close | Ignored

  let read input =
    let bytes length =
      let buffer = Bytes.create length in
      Lwt.map (fun () -> buffer) (Lwt_io.read_into_exactly input buffer 0 length)
    in
    Lwt.bind (bytes 2) (fun head ->
        let opcode = Char.code (Bytes.get head 0) land 0x0f in
        let length =
          match Char.code (Bytes.get head 1) land 0x7f with
          | 126 -> Lwt.map (fun b -> Bytes.get_uint16_be b 0) (bytes 2)
          | 127 -> Lwt.map (fun b -> Int64.to_int (Bytes.get_int64_be b 0)) (bytes 8)
          | short -> Lwt.return short
        in
        Lwt.bind length (fun length ->
            Lwt.bind (bytes 4) (fun mask ->
                Lwt.map
                  (fun payload ->
                    Bytes.iteri
                      (fun at c ->
                        Bytes.set payload at
                          (Char.chr (Char.code c lxor Char.code (Bytes.get mask (at land 3)))))
                      payload;
                    match opcode with
                    | 0x1 -> Text (Bytes.to_string payload)
                    | 0x8 -> Close
                    | _ -> Ignored)
                  (bytes length))))

  let text payload =
    let length = String.length payload in
    let header =
      if length < 126 then Printf.sprintf "\x81%c" (Char.chr length)
      else if length < 65536 then
        Printf.sprintf "\x81\x7e%c%c" (Char.chr (length lsr 8)) (Char.chr (length land 0xff))
      else
        let size = Bytes.create 8 in
        Bytes.set_int64_be size 0 (Int64.of_int length);
        "\x81\x7f" ^ Bytes.to_string size
    in
    header ^ payload

  let close = "\x88\x00"
end

let start ?callback ~root ~log ?collab ?pty commands =
  let token = Token.fresh () in
  Option.iter (fun relay -> Collab.Relay.own relay (Token.to_string token)) collab;
  let socket = Lwt_unix.socket Unix.PF_INET Unix.SOCK_STREAM 0 in
  Lwt_unix.setsockopt socket Unix.SO_REUSEADDR true;
  Lwt.bind (Lwt_unix.bind socket (Unix.ADDR_INET (Unix.inet_addr_loopback, 0))) (fun () ->
      Lwt_unix.listen socket 16;
      let port =
        match Lwt_unix.getsockname socket with
        | Unix.ADDR_INET (_, port) -> port
        | Unix.ADDR_UNIX _ -> 0
      in
      let origin = Printf.sprintf "http://127.0.0.1:%d" port in
      let origins sent =
        Option.fold collab
          ~none:(if sent = origin then Some sent else None)
          ~some:(fun relay -> Collab.Relay.origin relay ~local:origin sent)
      in
      let tokens candidate =
        Option.fold collab
          ~none:(Option.map ignore (Token.matches token candidate))
          ~some:(fun relay -> Option.map ignore (Collab.Relay.person relay candidate))
      in
      let respond output status headers body =
        Lwt_io.write output
          (Printf.sprintf "HTTP/1.1 %s\r\n%sContent-Length: %d\r\nConnection: close\r\n\r\n%s" status
             (String.concat "" (List.map (fun (k, v) -> k ^ ": " ^ v ^ "\r\n") headers))
             (String.length body) body)
      in
      let serve_file output (request : Request.t) =
        let path = if request.path = "/" then "/index.html" else request.path in
        let parts = String.split_on_char '/' path |> List.filter (fun part -> part <> "") in
        let file = List.fold_left Filename.concat root parts in
        let kind =
          List.assoc_opt (Filename.extension file)
            [
              (".html", "text/html; charset=utf-8");
              (".js", "text/javascript");
              (".mjs", "text/javascript");
              (".css", "text/css");
              (".woff2", "font/woff2");
              (".woff", "font/woff");
              (".svg", "image/svg+xml");
            ]
        in
        match
          ( List.exists (fun part -> part = ".." || part = ".") parts,
            kind,
            In_channel.with_open_bin file In_channel.input_all )
        with
        | false, Some kind, body ->
            respond output "200 OK" [ ("Content-Type", kind); ("Cache-Control", "no-store") ] body
        | _ -> respond output "404 Not Found" [] ""
        | exception Sys_error _ -> respond output "404 Not Found" [] ""
      in
      let stream input output (upgrade : Upgrade.t) =
        let send text =
          Telemetry.Metric.add Ws_frames 1 [ ("teaide.direction", `String "out") ];
          Telemetry.Metric.add Ws_bytes (String.length text) [ ("teaide.direction", `String "out") ];
          Lwt_io.atomic (fun output -> Lwt.bind (Lwt_io.write output (Frame.text text)) (fun () -> Lwt_io.flush output)) output
        in
        let inbound frame = send (Yojson.Safe.to_string (Protocol.inbound_to_json frame)) in
        let rec feed seq =
          Lwt.bind (Log.after log seq) (fun events ->
              Lwt.bind (Lwt_list.iter_s (fun event -> inbound (Protocol.Logged event)) events) (fun () ->
                  feed (seq + List.length events)))
        in
        let feeding = ref Lwt.return_unit and watching = ref Lwt.return_unit in
        let rec listen () =
          Lwt.bind (Frame.read input) (function
            | Frame.Close -> Lwt.return_unit
            | Frame.Ignored -> listen ()
            | Frame.Text text ->
                Telemetry.Metric.add Ws_frames 1 [ ("teaide.direction", `String "in") ];
                Telemetry.Metric.add Ws_bytes (String.length text) [ ("teaide.direction", `String "in") ];
                let handled =
                  match Yojson.Safe.from_string text with
                  | exception Yojson.Json_error report ->
                      inbound (Protocol.Replied (Problem { problem = Command_not_json { report } }))
                  | json -> (
                      match Protocol.command_of_json json with
                      | Ok (Protocol.Log_since { seq }) ->
                          Lwt.cancel !feeding;
                          feeding := feed seq;
                          Lwt.return_unit
                      | Ok (Protocol.Source_watch { sources }) ->
                          Lwt.cancel !watching;
                          watching := commands.watch ~sources ~reply:(fun reply -> inbound (Protocol.Replied reply));
                          Lwt.return_unit
                      | Ok command ->
                          let kind = Option.value ~default:"" Yojson.Safe.Util.(to_string_option (member "kind" json)) in
                          Telemetry.Span.lwt
                            (Option.fold ~none:Telemetry.Span.Entry
                               ~some:(fun context -> Telemetry.Span.Remote context)
                               (Option.bind Yojson.Safe.Util.(to_string_option (member "traceparent" json)) Telemetry.Context.of_traceparent))
                            ("command " ^ kind)
                            [ ("teaide.command", `String kind) ]
                            (fun _ -> commands.handle ~reply:(fun reply -> inbound (Protocol.Replied reply)) command)
                      | Error (`Protocol fault) ->
                          inbound (Protocol.Replied (Problem { problem = Command_unreadable { fault } })))
                in
                Lwt.bind handled listen)
        in
        Lwt.bind
          (Lwt_io.write output
             (Printf.sprintf
                "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: %s\r\n\r\n"
                upgrade.accept))
          (fun () ->
            Lwt.bind (Lwt_io.flush output) (fun () ->
                Lwt.finalize
                  (fun () -> Lwt.catch listen (fun _ -> Lwt.return_unit))
                  (fun () ->
                    Lwt.cancel !feeding;
                    Lwt.cancel !watching;
                    Lwt.catch (fun () -> Lwt_io.write output Frame.close) (fun _ -> Lwt.return_unit))))
      in
      let connection fd =
        let input = Lwt_io.of_fd ~mode:Lwt_io.input fd and output = Lwt_io.of_fd ~mode:Lwt_io.output fd in
        Lwt.finalize
          (fun () ->
            Lwt.catch
              (fun () ->
                Lwt.bind (Request.read input) (function
                  | None -> Lwt.return_unit
                  | Some ({ verb = Post body; path = "/v1/traces"; _ } as request) ->
                      let status =
                        match
                          ( Option.bind (List.assoc_opt "token" request.query) (Token.matches token),
                            List.assoc_opt "origin" request.headers )
                        with
                        | None, _ -> "403 Forbidden"
                        | Some _, Some sent when sent <> origin -> "403 Forbidden"
                        | Some _, (Some _ | None) -> (
                            match Telemetry.Browser.received body with
                            | Ok () -> "200 OK"
                            | Error (`Browser Telemetry.Browser.Not_recording) -> "202 Accepted"
                            | Error (`Browser (Telemetry.Browser.Not_json | Not_traces)) -> "400 Bad Request")
                      in
                      Lwt.bind (respond output status [ ("Content-Type", "application/json") ] "{}") (fun () -> Lwt_io.flush output)
                  | Some request -> (
                      match
                        ( Option.bind collab (fun relay ->
                              if String.starts_with ~prefix:"/collab/" request.path then Some relay else None),
                          Option.bind pty (fun route -> route ~path:request.path ~query:request.query),
                          Upgrade.admit ~origin:origins ~token:tokens request )
                      with
                      | Some relay, _, _ ->
                          Collab.Relay.serve relay ~local:origin
                            { path = request.path; query = request.query; headers = request.headers }
                            input output
                      | None, Some terminal, Ok upgrade -> Lwt.bind (Collab.Socket.accept ~key:upgrade.key input output) terminal
                      | None, None, Ok upgrade when request.path = "/ws" -> stream input output upgrade
                      | None, None, Ok _ -> Lwt.bind (respond output "404 Not Found" [] "") (fun () -> Lwt_io.flush output)
                      | None, _, Error (`Upgrade Upgrade.Not_websocket) -> (
                          match (request.path, callback) with
                          | "/oauth/callback", Some answered ->
                              Lwt.bind
                                (Lwt.bind (answered request.query) (fun page ->
                                     respond output "200 OK"
                                       [ ("Content-Type", "text/html; charset=utf-8"); ("Cache-Control", "no-store") ]
                                       page))
                                (fun () -> Lwt_io.flush output)
                          | _ -> Lwt.bind (serve_file output request) (fun () -> Lwt_io.flush output))
                      | None, _, Error (`Upgrade (Upgrade.Wrong_origin | Upgrade.Wrong_token)) ->
                          Lwt.bind (respond output "403 Forbidden" [] "") (fun () -> Lwt_io.flush output))))
              (fun _ -> Lwt.return_unit))
          (fun () -> Lwt.catch (fun () -> Lwt_unix.close fd) (fun _ -> Lwt.return_unit))
      in
      let rec accept () =
        Lwt.bind (Lwt_unix.accept socket) (fun (fd, _) ->
            (try Lwt_unix.setsockopt fd Unix.TCP_NODELAY true with Unix.Unix_error _ -> ());
            Lwt.async (fun () -> connection fd);
            accept ())
      in
      Lwt.return
        {
          url = Printf.sprintf "%s/?token=%s" origin (Token.to_string token);
          origin;
          stopped = accept ();
        })
