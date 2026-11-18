(** Secret given to the UI at launch; a connection without it is refused. *)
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

(** An HTTP request line and headers, header names lowercased. *)
module Request : sig
  type t = private {
    path : string;
    query : (string * string) list;
    headers : (string * string) list;
  }

  val read : Unix.file_descr -> t option
end = struct
  type t = {
    path : string;
    query : (string * string) list;
    headers : (string * string) list;
  }

  let read fd =
    let buffer = Buffer.create 1024 and byte = Bytes.create 1 in
    let rec head () =
      if Buffer.length buffer > 16_384 then None
      else if
        Buffer.length buffer >= 4
        && Buffer.sub buffer (Buffer.length buffer - 4) 4 = "\r\n\r\n"
      then Some (Buffer.contents buffer)
      else if Unix.read fd byte 0 1 = 1 then (
        Buffer.add_bytes buffer byte;
        head ())
      else None
    in
    Option.bind (head ()) (fun text ->
        match String.split_on_char '\n' text |> List.map String.trim with
        | line :: rest -> (
            match String.split_on_char ' ' line with
            | [ "GET"; target; _ ] ->
                let path, query =
                  match String.index_opt target '?' with
                  | None -> (target, [])
                  | Some at ->
                      ( String.sub target 0 at,
                        String.sub target (at + 1)
                          (String.length target - at - 1)
                        |> String.split_on_char '&'
                        |> List.filter_map (fun pair ->
                               Option.map
                                 (fun eq ->
                                   ( String.sub pair 0 eq,
                                     String.sub pair (eq + 1)
                                       (String.length pair - eq - 1) ))
                                 (String.index_opt pair '=')) )
                in
                let headers =
                  List.filter_map
                    (fun header ->
                      Option.map
                        (fun colon ->
                          ( String.lowercase_ascii (String.sub header 0 colon),
                            String.trim
                              (String.sub header (colon + 1)
                                 (String.length header - colon - 1)) ))
                        (String.index_opt header ':'))
                    rest
                in
                Some { path; query; headers }
            | _ -> None)
        | [] -> None)
end

(** A WebSocket upgrade that passed the origin and token checks. *)
module Upgrade : sig
  type t = private { accept : string; since : int }
  type refusal = Not_websocket | Wrong_origin | Wrong_token

  val admit :
    origin:string ->
    token:Token.t ->
    Request.t ->
    (t, [> `Upgrade of refusal ]) result
end = struct
  type t = { accept : string; since : int }
  type refusal = Not_websocket | Wrong_origin | Wrong_token

  let admit ~origin ~token (request : Request.t) =
    let header name = List.assoc_opt name request.headers in
    let query name = List.assoc_opt name request.query in
    match
      ( request.path,
        header "sec-websocket-key",
        header "origin",
        Option.bind (query "token") (Token.matches token) )
    with
    | "/ws", Some key, Some sent, Some _ when sent = origin ->
        let accept =
          Digestif.SHA1.(
            digest_string (key ^ "258EAFA5-E914-47DA-95CA-C5AB0DC85B11")
            |> to_raw_string)
          |> Base64.encode_exn
        in
        let since =
          Option.value ~default:0
            (Option.bind (query "since") int_of_string_opt)
        in
        Ok { accept; since }
    | "/ws", Some _, Some sent, _ when sent <> origin ->
        Error (`Upgrade Wrong_origin)
    | "/ws", Some _, None, _ -> Error (`Upgrade Wrong_origin)
    | "/ws", Some _, Some _, _ -> Error (`Upgrade Wrong_token)
    | _ -> Error (`Upgrade Not_websocket)
end

(** Append-only event log; [seq] is the 1-based position. *)
module Log : sig
  type t

  val create : unit -> t
  val append : t -> kind:string -> payload:Yojson.Safe.t -> unit
  val after : t -> int -> string list
end = struct
  type t = { events : string Dynarray.t; lock : Mutex.t; grown : Condition.t }

  let create () =
    { events = Dynarray.create (); lock = Mutex.create (); grown = Condition.create () }

  let append t ~kind ~payload =
    Mutex.protect t.lock (fun () ->
        let seq = Dynarray.length t.events + 1 in
        `Assoc
          [
            ("seq", `Int seq);
            ("ts", `Float (Unix.gettimeofday ()));
            ("session", `String "s_spike");
            ("kind", `String kind);
            ("payload", payload);
          ]
        |> Yojson.Safe.to_string |> Dynarray.add_last t.events;
        Condition.broadcast t.grown)

  let after t seq =
    Mutex.protect t.lock (fun () ->
        while Dynarray.length t.events <= seq do
          Condition.wait t.grown t.lock
        done;
        List.init (Dynarray.length t.events - seq) (fun at ->
            Dynarray.get t.events (seq + at)))
end

let () =
  Sys.set_signal Sys.sigpipe Sys.Signal_ignore;
  let root = Sys.argv.(1) and log = Log.create () and token = Token.fresh () in
  let socket = Unix.socket Unix.PF_INET Unix.SOCK_STREAM 0 in
  Unix.setsockopt socket Unix.SO_REUSEADDR true;
  Unix.bind socket (Unix.ADDR_INET (Unix.inet_addr_loopback, 0));
  Unix.listen socket 16;
  let port =
    match Unix.getsockname socket with
    | Unix.ADDR_INET (_, port) -> port
    | Unix.ADDR_UNIX _ -> failwith "unix socket"
  in
  let origin = Printf.sprintf "http://127.0.0.1:%d" port in
  Printf.printf "%s/index.html?token=%s\n%!" origin (Token.to_string token);
  let started = Atomic.make `Idle in
  let generate () =
    let step at =
      Log.append log ~kind:"agent.step"
        ~payload:(`Assoc [ ("agent", `Int (at mod 7)); ("step", `Int at) ])
    in
    let begun = Unix.gettimeofday () in
    for at = 1 to 1000 do
      step at;
      Thread.delay (Float.max 0. (begun +. (float at /. 100.) -. Unix.gettimeofday ()))
    done;
    for at = 1001 to 3000 do
      step at
    done
  in
  let write fd text =
    let length = String.length text in
    let header =
      if length < 126 then Printf.sprintf "\x81%c" (Char.chr length)
      else Printf.sprintf "\x81\x7e%c%c" (Char.chr (length lsr 8)) (Char.chr (length land 0xff))
    in
    let frame = Bytes.of_string (header ^ text) in
    ignore (Unix.write fd frame 0 (Bytes.length frame))
  in
  let respond fd status headers body =
    let text =
      Printf.sprintf "HTTP/1.1 %s\r\n%sContent-Length: %d\r\n\r\n%s" status
        (String.concat "" (List.map (fun (k, v) -> k ^ ": " ^ v ^ "\r\n") headers))
        (String.length body) body
    in
    ignore (Unix.write_substring fd text 0 (String.length text))
  in
  let serve fd =
    Fun.protect ~finally:(fun () -> Unix.close fd) (fun () ->
        match Request.read fd with
        | None -> ()
        | Some request -> (
            match Upgrade.admit ~origin ~token request with
            | Ok upgrade -> (
                let text =
                  Printf.sprintf
                    "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: %s\r\n\r\n"
                    upgrade.accept
                in
                ignore (Unix.write_substring fd text 0 (String.length text));
                if Atomic.compare_and_set started `Idle `Running then
                  ignore (Thread.create generate ());
                let listen () =
                  let exactly length =
                    let bytes = Bytes.create length in
                    let rec fill at =
                      if at = length then Some bytes
                      else
                        match Unix.read fd bytes at (length - at) with
                        | 0 -> None
                        | got -> fill (at + got)
                    in
                    fill 0
                  in
                  let rec frames () =
                    match exactly 2 with
                    | None -> ()
                    | Some head ->
                        let opcode = Char.code (Bytes.get head 0) land 0x0f in
                        let short = Char.code (Bytes.get head 1) land 0x7f in
                        let length =
                          match short with
                          | 126 ->
                              Option.fold ~none:0
                                ~some:(fun b -> Bytes.get_uint16_be b 0)
                                (exactly 2)
                          | 127 ->
                              Option.fold ~none:0
                                ~some:(fun b -> Int64.to_int (Bytes.get_int64_be b 0))
                                (exactly 8)
                          | n -> n
                        in
                        ignore (exactly (4 + length));
                        if opcode = 0x8 then (
                          ignore (Unix.write_substring fd "\x88\x00" 0 2);
                          Unix.shutdown fd Unix.SHUTDOWN_ALL)
                        else frames ()
                  in
                  try frames () with Unix.Unix_error _ -> ()
                in
                ignore (Thread.create listen ());
                let rec stream sent =
                  let events = Log.after log sent in
                  List.iter (write fd) events;
                  stream (sent + List.length events)
                in
                try stream upgrade.since with Unix.Unix_error _ -> ())
            | Error (`Upgrade Upgrade.Not_websocket) -> (
                let file = Filename.concat root (String.sub request.path 1 (String.length request.path - 1)) in
                match
                  ( String.split_on_char '/' request.path |> List.mem "..",
                    In_channel.with_open_bin file In_channel.input_all )
                with
                | false, body ->
                    respond fd "200 OK"
                      [ ("Content-Type", if Filename.check_suffix file ".js" then "text/javascript" else "text/html") ]
                      body
                | true, _ -> respond fd "404 Not Found" [] ""
                | exception Sys_error _ -> respond fd "404 Not Found" [] "")
            | Error (`Upgrade (Upgrade.Wrong_origin | Upgrade.Wrong_token)) ->
                respond fd "403 Forbidden" [] ""))
  in
  while true do
    let fd, _ = Unix.accept socket in
    ignore (Thread.create serve fd)
  done
