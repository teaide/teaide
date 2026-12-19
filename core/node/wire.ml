open Jsonkit.Primitives

type error = Unreachable of string | Refused of string | Closed

(** A frame of the core, of which only a reply is read here. *)
type frame = { reply : Protocol.Json.t option [@option] } [@@deriving of_json]

(** What a call or a command waits for. *)
type waiter =
  | Answer of (Yojson.Safe.t, [ `Wire of error | `Refused of Protocol.problem ]) result Lwt.u
  | Barrier of Protocol.problem option ref * unit Lwt.u

type t = {
  output : Lwt_io.output_channel;
  waiting : (string, waiter) Hashtbl.t;
  commands : Lwt_mutex.t;
  mutable problem : Protocol.problem option ref option;
  mutable counter : int;
  ended : unit Lwt.t;
}

let random_bytes count =
  In_channel.with_open_bin "/dev/urandom" (fun channel -> Option.get (In_channel.really_input_string channel count))

let send t text =
  let frame payload =
    let length = String.length payload in
    let mask = random_bytes 4 in
    let header =
      if length < 126 then Printf.sprintf "\x81%c" (Char.chr (0x80 lor length))
      else if length < 65536 then Printf.sprintf "\x81\xfe%c%c" (Char.chr (length lsr 8)) (Char.chr (length land 0xff))
      else
        let size = Bytes.create 8 in
        Bytes.set_int64_be size 0 (Int64.of_int length);
        "\x81\xff" ^ Bytes.to_string size
    in
    header ^ mask ^ String.mapi (fun at c -> Char.chr (Char.code c lxor Char.code mask.[at land 3])) payload in
  Lwt.catch
    (fun () -> Lwt_io.atomic (fun output -> Lwt.bind (Lwt_io.write output (frame text)) (fun () -> Lwt_io.flush output)) t.output)
    (fun _ -> Lwt.return_unit)

let connect ~heard ~port ~token =
  let read_message input =
    let bytes length =
      let buffer = Bytes.create length in
      Lwt.map (fun () -> Bytes.to_string buffer) (Lwt_io.read_into_exactly input buffer 0 length)
    in
    let rec next pieces =
      Lwt.bind (bytes 2) (fun head ->
          let fin = Char.code head.[0] land 0x80 <> 0 and opcode = Char.code head.[0] land 0x0f in
          let masked = Char.code head.[1] land 0x80 <> 0 in
          let length =
            match Char.code head.[1] land 0x7f with
            | 126 -> Lwt.map (fun b -> (Char.code b.[0] lsl 8) lor Char.code b.[1]) (bytes 2)
            | 127 -> Lwt.map (fun b -> Int64.to_int (String.get_int64_be b 0)) (bytes 8)
            | short -> Lwt.return short
          in
          Lwt.bind length (fun length ->
              Lwt.bind (if masked then bytes 4 else Lwt.return "") (fun mask ->
                  Lwt.bind (bytes length) (fun payload ->
                      let payload = if masked then String.mapi (fun at c -> Char.chr (Char.code c lxor Char.code mask.[at land 3])) payload else payload in
                      match (opcode, fin) with
                      | 0x8, _ -> Lwt.return_none
                      | (0x1 | 0x0), true -> Lwt.return_some (String.concat "" (List.rev (payload :: pieces)))
                      | (0x1 | 0x0), false -> next (payload :: pieces)
                      | _ -> next pieces))))
    in
    Lwt.catch (fun () -> next []) (fun _ -> Lwt.return_none) in
  let socket = Lwt_unix.socket Unix.PF_INET Unix.SOCK_STREAM 0 in
  Lwt.catch
    (fun () ->
      Lwt.bind (Lwt_unix.connect socket (Unix.ADDR_INET (Unix.inet_addr_loopback, port))) (fun () ->
          (try Lwt_unix.setsockopt socket Unix.TCP_NODELAY true with Unix.Unix_error _ -> ());
          let input = Lwt_io.of_fd ~mode:Lwt_io.input socket and output = Lwt_io.of_fd ~mode:Lwt_io.output socket in
          let key = Base64.encode_exn (random_bytes 16) in
          Lwt.bind
            (Lwt_io.write output
               (Printf.sprintf
                  "GET /ws?token=%s HTTP/1.1\r\nHost: 127.0.0.1:%d\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: %s\r\nSec-WebSocket-Version: 13\r\nOrigin: http://127.0.0.1:%d\r\n\r\n"
                  token port key port))
            (fun () ->
              Lwt.bind (Lwt_io.flush output) (fun () ->
                  Lwt.bind (Lwt_io.read_line_opt input) (fun status ->
                      let rec headers () = Lwt.bind (Lwt_io.read_line_opt input) (function Some "" | Some "\r" | None -> Lwt.return_unit | Some _ -> headers ()) in
                      match Option.map (fun line -> (String.trim line, Status.of_line line)) status with
                      | Some (_, Some (Named Switching_protocols)) ->
                          Lwt.bind (headers ()) (fun () ->
                              let ended, finish = Lwt.wait () in
                              let t =
                                { output; waiting = Hashtbl.create 16; commands = Lwt_mutex.create (); problem = None; counter = 0; ended }
                              in
                              let rec listen () =
                                Lwt.bind (read_message input) (function
                                  | None ->
                                      Hashtbl.iter
                                        (fun _ -> function
                                          | Answer resolver -> Lwt.wakeup_later resolver (Error (`Wire Closed))
                                          | Barrier (_, resolver) -> Lwt.wakeup_later resolver ())
                                        t.waiting;
                                      Hashtbl.reset t.waiting;
                                      Lwt.wakeup_later finish ();
                                      Lwt.return_unit
                                  | Some text ->
                                      (match Option.bind (Result.to_option (Derived.parsed frame_of_json text)) (fun frame -> Option.bind frame.reply (fun reply -> Result.to_option (Protocol.reply_parsed reply))) with
                                      | None -> ()
                                      | Some reply -> (
                                          let settled call = Hashtbl.remove t.waiting call in
                                          match reply with
                                          | Tool_answered { call; result } when Hashtbl.mem t.waiting call -> (
                                              match Hashtbl.find t.waiting call with
                                              | Answer resolver -> settled call; Lwt.wakeup_later resolver (Ok result)
                                              | Barrier (_, resolver) -> settled call; Lwt.wakeup_later resolver ())
                                          | Tool_refused { call; problem } when Hashtbl.mem t.waiting call -> (
                                              match Hashtbl.find t.waiting call with
                                              | Answer resolver -> settled call; Lwt.wakeup_later resolver (Error (`Refused problem))
                                              | Barrier (_, resolver) -> settled call; Lwt.wakeup_later resolver ())
                                          | Problem { problem } ->
                                              Option.iter (fun seen -> seen := Some problem) t.problem;
                                              heard reply
                                          | _ -> heard reply));
                                      listen ())
                              in
                              Lwt.async listen;
                              Lwt.return_ok t)
                      | Some (line, _) ->
                          Lwt.bind (Lwt_unix.close socket) (fun () -> Lwt.return_error (`Wire (Refused line)))
                      | None -> Lwt.bind (Lwt_unix.close socket) (fun () -> Lwt.return_error (`Wire Closed)))))))
    (fun failure ->
      Lwt.bind (Lwt.catch (fun () -> Lwt_unix.close socket) (fun _ -> Lwt.return_unit)) (fun () ->
          Lwt.return_error
            (`Wire (Unreachable (match failure with Unix.Unix_error (code, _, _) -> Unix.error_message code | other -> Printexc.to_string other)))))

let fresh t prefix =
  t.counter <- t.counter + 1;
  Printf.sprintf "%s-%d" prefix t.counter

let call t ~integration ~tool arguments =
  match Lwt.state t.ended with
  | Lwt.Return () -> Lwt.return_error (`Wire Closed)
  | Lwt.Sleep | Lwt.Fail _ ->
      let id = fresh t "node" in
      let answered, resolver = Lwt.wait () in
      Hashtbl.replace t.waiting id (Answer resolver);
      Lwt.bind
        (send t
           (Yojson.Safe.to_string (Protocol.command_to_json (Tool_call { call = id; integration; tool; arguments }))))
        (fun () ->
          Lwt.map (function Ok result -> Ok result | Error (`Wire error) -> Error (`Wire error) | Error (`Refused problem) -> Error (`Refused problem)) answered)

let command t command =
  Lwt_mutex.with_lock t.commands (fun () ->
      match Lwt.state t.ended with
      | Lwt.Return () -> Lwt.return_error (`Wire Closed)
      | Lwt.Sleep | Lwt.Fail _ ->
          let seen = ref None and id = fresh t "barrier" in
          let settled, resolver = Lwt.wait () in
          t.problem <- Some seen;
          Hashtbl.replace t.waiting id (Barrier (seen, resolver));
          Lwt.bind (send t (Yojson.Safe.to_string command)) (fun () ->
              Lwt.bind
                (send t
                   (Yojson.Safe.to_string (Protocol.command_to_json (Tool_call { call = id; integration = "agents"; tool = "waiting"; arguments = Derived.no_fields }))))
                (fun () ->
                  Lwt.map
                    (fun () ->
                      t.problem <- None;
                      match (!seen, Lwt.state t.ended) with
                      | Some problem, _ -> Error (`Refused problem)
                      | None, Lwt.Return () -> Error (`Wire Closed)
                      | None, (Lwt.Sleep | Lwt.Fail _) -> Ok ())
                    settled)))

let post t json = send t (Yojson.Safe.to_string json)
let closed t = t.ended
let close t = Lwt.catch (fun () -> Lwt_io.close t.output) (fun _ -> Lwt.return_unit)

let json_of_error error =
  Fault.json
    (match error with
    | Unreachable report -> { (Fault.coded Core_unreachable) with report = Some report }
    | Refused status -> { (Fault.coded Core_refused) with status = Some (Foreign (`String status)) }
    | Closed -> Fault.coded Core_closed)
