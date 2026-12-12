open Lwt.Syntax

type t = { input : Lwt_io.input_channel; output : Lwt_io.output_channel; socket : Lwt_unix.file_descr; lock : Lwt_mutex.t }
type error = Unreachable of string | Refused of { status : int; body : string }

let write t opcode payload =
  let frame opcode payload =
    let length = String.length payload in
    let mask = Cloud_seal.Entropy.octets 4 in
    let first = Char.chr (0x80 lor opcode) in
    let header =
      if length < 126 then Printf.sprintf "%c%c" first (Char.chr (0x80 lor length))
      else if length < 65536 then Printf.sprintf "%c\xfe%c%c" first (Char.chr (length lsr 8)) (Char.chr (length land 0xff))
      else
        let size = Bytes.create 8 in
        Bytes.set_int64_be size 0 (Int64.of_int length);
        Printf.sprintf "%c\xff%s" first (Bytes.to_string size)
    in
    header ^ mask ^ String.mapi (fun at c -> Char.chr (Char.code c lxor Char.code mask.[at land 3])) payload in
  Lwt.catch
    (fun () ->
      Lwt_mutex.with_lock t.lock (fun () ->
          let* () = Lwt_io.write t.output (frame opcode payload) in
          Lwt_io.flush t.output))
    (fun _ -> Lwt.return_unit)

let send t text = write t 0x1 text

let receive t =
  let bytes length =
    let buffer = Bytes.create length in
    Lwt.map (fun () -> Bytes.to_string buffer) (Lwt_io.read_into_exactly t.input buffer 0 length)
  in
  let rec next pieces =
    let* head = bytes 2 in
    let fin = Char.code head.[0] land 0x80 <> 0 and opcode = Char.code head.[0] land 0x0f in
    let* length =
      match Char.code head.[1] land 0x7f with
      | 126 -> Lwt.map (fun b -> (Char.code b.[0] lsl 8) lor Char.code b.[1]) (bytes 2)
      | 127 -> Lwt.map (fun b -> Int64.to_int (String.get_int64_be b 0)) (bytes 8)
      | short -> Lwt.return short
    in
    let* mask = match Char.code head.[1] land 0x80 with 0 -> Lwt.return "" | _ -> bytes 4 in
    let* payload = bytes length in
    let payload = match mask with "" -> payload | mask -> String.mapi (fun at c -> Char.chr (Char.code c lxor Char.code mask.[at land 3])) payload in
    match (opcode, fin) with
    | 0x8, _ -> Lwt.return_none
    | 0x9, _ ->
        let* () = write t 0xA payload in
        next pieces
    | (0x1 | 0x2 | 0x0), true -> Lwt.return_some (String.concat "" (List.rev (payload :: pieces)))
    | (0x1 | 0x2 | 0x0), false -> next (payload :: pieces)
    | _ -> next pieces
  in
  Lwt.catch (fun () -> next []) (fun _ -> Lwt.return_none)

let connect (origin : Cloud_wire.Origin.t) ~path ~authorization =
  let* connected = Http.connect origin in
  match connected with
  | Error (`Http (Http.Unreachable report | Garbled report)) -> Lwt.return_error (`Socket (Unreachable report))
  | Ok socket ->
      let input = Lwt_io.of_fd ~mode:Lwt_io.input socket and output = Lwt_io.of_fd ~mode:Lwt_io.output socket in
      Lwt.catch
        (fun () ->
          let key = Base64.encode_exn (Cloud_seal.Entropy.octets 16) in
          let* () =
            Lwt_io.write output
              (Printf.sprintf
                 "GET %s HTTP/1.1\r\nHost: %s:%d\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: %s\r\nSec-WebSocket-Version: 13\r\nAuthorization: %s\r\n\r\n"
                 path origin.host origin.port key authorization)
          in
          let* () = Lwt_io.flush output in
          let* status = Lwt_io.read_line_opt input in
          let rec headers length =
            let* line = Lwt_io.read_line_opt input in
            match Option.map String.trim line with
            | None | Some "" -> Lwt.return length
            | Some line -> (
                match String.index_opt line ':' with
                | Some at when String.lowercase_ascii (String.sub line 0 at) = "content-length" ->
                    headers (int_of_string_opt (String.trim (String.sub line (at + 1) (String.length line - at - 1))))
                | Some _ | None -> headers length)
          in
          let* length = headers None in
          let code = Option.bind status (fun status -> match String.split_on_char ' ' status with _ :: code :: _ -> int_of_string_opt code | _ -> None) in
          match code with
          | Some 101 -> Lwt.return_ok { input; output; socket; lock = Lwt_mutex.create () }
          | other ->
              let* body =
                Option.fold ~none:(Lwt.return "")
                  ~some:(fun length ->
                    let buffer = Bytes.create length in
                    Lwt.catch (fun () -> Lwt.map (fun () -> Bytes.to_string buffer) (Lwt_io.read_into_exactly input buffer 0 length)) (fun _ -> Lwt.return ""))
                  length
              in
              let* () = Lwt.catch (fun () -> Lwt_unix.close socket) (fun _ -> Lwt.return_unit) in
              Lwt.return_error (`Socket (Refused { status = Option.value other ~default:0; body })))
        (fun failure ->
          let* () = Lwt.catch (fun () -> Lwt_unix.close socket) (fun _ -> Lwt.return_unit) in
          Lwt.return_error (`Socket (Unreachable (match failure with Unix.Unix_error (code, _, _) -> Unix.error_message code | other -> Printexc.to_string other))))

let close t =
  let* () = write t 0x8 "" in
  Lwt.catch (fun () -> Lwt_unix.close t.socket) (fun _ -> Lwt.return_unit)
