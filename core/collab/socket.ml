type message = Binary of string | Text of string
type ending = Done | Refused

(** Whether this side already sent its close frame; a second one would break the closing handshake. *)
type phase = Open | Closed

type t = { input : Lwt_io.input_channel; output : Lwt_io.output_channel; writing : Lwt_mutex.t; mutable phase : phase }

(** One frame as read: its opcode, whether it ends a message, and the unmasked payload. *)
type frame = { opcode : int; final : [ `Final | `Continued ]; payload : string }

let respond output status =
  Lwt.bind
    (Lwt_io.write output (Printf.sprintf "HTTP/1.1 %s\r\nContent-Length: 0\r\nConnection: close\r\n\r\n" (Status.line status)))
    (fun () -> Lwt_io.flush output)

let accept ~key input output =
  let accept =
    Base64.encode_exn
      Digestif.SHA1.(to_raw_string (digest_string (key ^ "258EAFA5-E914-47DA-95CA-C5AB0DC85B11")))
  in
  Lwt.bind
    (Lwt_io.write output
       (Printf.sprintf
          "HTTP/1.1 %s\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: %s\r\n\r\n"
          (Status.line Switching_protocols) accept))
    (fun () -> Lwt.map (fun () -> { input; output; writing = Lwt_mutex.create (); phase = Open }) (Lwt_io.flush output))

let write t opcode payload =
  let length = String.length payload in
  let header =
    if length < 126 then Printf.sprintf "%c%c" (Char.chr (0x80 lor opcode)) (Char.chr length)
    else if length < 65536 then
      Printf.sprintf "%c\x7e%c%c" (Char.chr (0x80 lor opcode)) (Char.chr (length lsr 8)) (Char.chr (length land 0xff))
    else
      let size = Bytes.create 8 in
      Bytes.set_int64_be size 0 (Int64.of_int length);
      Printf.sprintf "%c\x7f%s" (Char.chr (0x80 lor opcode)) (Bytes.to_string size)
  in
  Lwt_mutex.with_lock t.writing (fun () ->
      Lwt.bind (Lwt_io.write t.output (header ^ payload)) (fun () -> Lwt_io.flush t.output))

let send t = function Binary payload -> write t 0x2 payload | Text payload -> write t 0x1 payload

let close t ending =
  let code = match ending with Done -> 1000 | Refused -> 4400 in
  match t.phase with
  | Closed -> Lwt.return_unit
  | Open ->
      t.phase <- Closed;
      Lwt.catch
        (fun () -> write t 0x8 (Printf.sprintf "%c%c" (Char.chr (code lsr 8)) (Char.chr (code land 0xff))))
        (fun _ -> Lwt.return_unit)

let receive t =
  let limit = 32 * 1024 * 1024 in
  let bytes length =
    let buffer = Bytes.create length in
    Lwt.map (fun () -> buffer) (Lwt_io.read_into_exactly t.input buffer 0 length)
  in
  let frame () =
    Lwt.bind (bytes 2) (fun head ->
        let length =
          match Char.code (Bytes.get head 1) land 0x7f with
          | 126 -> Lwt.map (fun b -> Bytes.get_uint16_be b 0) (bytes 2)
          | 127 -> Lwt.map (fun b -> Int64.to_int (Bytes.get_int64_be b 0)) (bytes 8)
          | short -> Lwt.return short
        in
        Lwt.bind length (fun length ->
            if length < 0 || length > limit then Lwt.fail_with "oversized frame"
            else
              Lwt.bind (bytes 4) (fun mask ->
                  Lwt.map
                    (fun payload ->
                      Bytes.iteri
                        (fun at c ->
                          Bytes.set payload at (Char.chr (Char.code c lxor Char.code (Bytes.get mask (at land 3)))))
                        payload;
                      {
                        opcode = Char.code (Bytes.get head 0) land 0x0f;
                        final = (if Char.code (Bytes.get head 0) land 0x80 <> 0 then `Final else `Continued);
                        payload = Bytes.to_string payload;
                      })
                    (bytes length))))
  in
  let rec assemble started parts =
    Lwt.bind (frame ()) (fun { opcode; final; payload } ->
        match (opcode, started, final) with
        | 0x8, _, _ -> Lwt.map (fun () -> None) (close t Done)
        | 0x9, _, _ -> Lwt.bind (write t 0xa payload) (fun () -> assemble started parts)
        | 0xa, _, _ -> assemble started parts
        | (0x1 | 0x2), None, `Continued -> assemble (Some opcode) [ payload ]
        | (0x1 | 0x2), None, `Final -> Lwt.return_some (opcode, payload)
        | 0x0, Some _, _ when List.fold_left (fun total part -> total + String.length part) 0 parts > limit ->
            Lwt.fail_with "oversized message"
        | 0x0, Some first, `Continued -> assemble (Some first) (payload :: parts)
        | 0x0, Some first, `Final -> Lwt.return_some (first, String.concat "" (List.rev (payload :: parts)))
        | _ -> Lwt.fail_with "unexpected frame")
  in
  Lwt.catch
    (fun () ->
      Lwt.map
        (Option.map (fun (opcode, payload) -> match opcode with 0x1 -> Text payload | _ -> Binary payload))
        (assemble None []))
    (fun _ -> Lwt.return_none)
