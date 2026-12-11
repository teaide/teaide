type error = Unreachable of string | Refused of string | Closed

(** What a call or a command waits for. *)
type waiter =
  | Answer of (Yojson.Safe.t, [ `Wire of error | `Refused of Yojson.Safe.t ]) result Lwt.u
  | Barrier of Yojson.Safe.t option ref * unit Lwt.u

type t = {
  output : Lwt_io.output_channel;
  waiting : (string, waiter) Hashtbl.t;
  commands : Lwt_mutex.t;
  mutable problem : Yojson.Safe.t option ref option;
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
                      match Option.map String.trim status with
                      | Some line when String.starts_with ~prefix:"HTTP/1.1 101" line ->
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
                                      (match Yojson.Safe.from_string text with
                                      | exception Yojson.Json_error _ -> ()
                                      | json -> (
                                          let open Yojson.Safe.Util in
                                          let reply = member "reply" json in
                                          let payload = member "payload" reply in
                                          let call = to_string_option (member "call" payload) in
                                          match (to_string_option (member "kind" reply), Option.bind call (Hashtbl.find_opt t.waiting)) with
                                          | Some "tool.answered", Some (Answer resolver) ->
                                              Hashtbl.remove t.waiting (Option.get call);
                                              Lwt.wakeup_later resolver (Ok (member "result" payload))
                                          | Some "tool.refused", Some (Answer resolver) ->
                                              Hashtbl.remove t.waiting (Option.get call);
                                              Lwt.wakeup_later resolver (Error (`Refused (member "problem" payload)))
                                          | Some ("tool.answered" | "tool.refused"), Some (Barrier (_, resolver)) ->
                                              Hashtbl.remove t.waiting (Option.get call);
                                              Lwt.wakeup_later resolver ()
                                          | Some "problem", _ ->
                                              Option.iter (fun seen -> seen := Some (member "problem" payload)) t.problem;
                                              heard json
                                          | _ -> heard json));
                                      listen ())
                              in
                              Lwt.async listen;
                              Lwt.return_ok t)
                      | Some line ->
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
           (Yojson.Safe.to_string
              (`Assoc
                [
                  ("kind", `String "tool.call");
                  ("payload", `Assoc [ ("call", `String id); ("integration", `String integration); ("tool", `String tool); ("arguments", arguments) ]);
                ])))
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
                   (Yojson.Safe.to_string
                      (`Assoc
                        [
                          ("kind", `String "tool.call");
                          ("payload", `Assoc [ ("call", `String id); ("integration", `String "agents"); ("tool", `String "waiting"); ("arguments", `Assoc []) ]);
                        ])))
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

let json_of_error = function
  | Unreachable report -> `Assoc [ ("code", `String "core_unreachable"); ("report", `String report) ]
  | Refused status -> `Assoc [ ("code", `String "core_refused"); ("status", `String status) ]
  | Closed -> `Assoc [ ("code", `String "core_closed") ]
