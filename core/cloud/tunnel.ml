open Jsonkit.Primitives
open Lwt.Syntax

type carrier = { send : string -> unit Lwt.t; receive : unit -> string option Lwt.t; close : unit -> unit Lwt.t }
type error = Silent | Stranger of string | Sealing of Cloud_seal.Channel.error

type greeting = { device : string; hello : Derived.Foreign.t } [@@deriving to_json]

let say (credentials : Credentials.t) carrier hello =
  let greeting =
    greeting_to_json {
      device = Cloud_wire.Device.Id.to_string credentials.device.id;
      hello = Derived.Foreign.taken (Cloud_wire.Decode.encoded (Cloud_seal.Channel.Hello.to_octets hello));
    }
  in
  carrier.send (Yojson.Basic.to_string greeting)

let heard carrier =
  let+ frame = carrier.receive () in
  match frame with
  | None -> Error (`Tunnel Silent)
  | Some text -> (
      match Yojson.Safe.from_string text with
      | exception Yojson.Json_error _ -> Error (`Tunnel (Stranger "a hello that is not JSON"))
      | json -> (
          match
            ( Cloud_wire.Device.Id.of_json "device" json,
              Cloud_wire.Decode.parsed "hello" ~expected:"32 octets" Cloud_seal.Channel.Hello.of_octets (Cloud_wire.Decode.octets "hello" json) )
          with
          | Ok device, Ok hello -> Ok (device, hello)
          | Error (`Cloud_wire (error : Cloud_wire.Decode.error)), _ | _, Error (`Cloud_wire error) -> Error (`Tunnel (Stranger (error.at ^ ": " ^ error.expected)))))

let open_ credentials ~(peer : Cloud_wire.Device.t) carrier =
  let pending, hello = Cloud_seal.Channel.start () in
  let* () = say credentials carrier hello in
  let+ answered = heard carrier in
  Result.bind answered (fun (device, theirs) ->
      match Cloud_wire.Device.Id.equal device peer.id with
      | true -> Cloud_seal.Channel.agree credentials.keys pending Opener ~peer:peer.box theirs |> Result.map_error (fun (`Seal error) -> `Tunnel (Sealing error))
      | false -> Error (`Tunnel (Stranger (Cloud_wire.Device.Id.to_string device))))

let answer credentials ~known carrier =
  let* opened = heard carrier in
  match opened with
  | Error failure -> Lwt.return_error failure
  | Ok (device, theirs) -> (
      let* found = known device in
      match found with
      | None -> Lwt.return_error (`Tunnel (Stranger (Cloud_wire.Device.Id.to_string device)))
      | Some (peer : Cloud_wire.Device.t) ->
          let pending, hello = Cloud_seal.Channel.start () in
          let+ () = say credentials carrier hello in
          Cloud_seal.Channel.agree credentials.keys pending Answerer ~peer:peer.box theirs
          |> Result.map (fun channel -> (peer, channel))
          |> Result.map_error (fun (`Seal error) -> `Tunnel (Sealing error)))

let pump channel carrier socket =
  let quietly run = Lwt.catch run (fun _ -> Lwt.return_unit) in
  let rec up channel buffer =
    let* count = Lwt.catch (fun () -> Lwt_unix.read socket buffer 0 (Bytes.length buffer)) (fun _ -> Lwt.return 0) in
    match Cloud_seal.Channel.seal channel (Bytes.sub_string buffer 0 count) with
    | Error (`Seal _) -> Lwt.return_unit
    | Ok (channel, sealed) -> (
        let* () = carrier.send sealed in
        match count with 0 -> Lwt.return_unit | _ -> up channel buffer)
  in
  let rec down channel =
    let* frame = carrier.receive () in
    match Option.map (Cloud_seal.Channel.unseal channel) frame with
    | None | Some (Error (`Seal _)) -> quietly (fun () -> Lwt_unix.close socket)
    | Some (Ok (_, "")) -> quietly (fun () -> Lwt.return (Lwt_unix.shutdown socket Unix.SHUTDOWN_SEND))
    | Some (Ok (channel, plain)) ->
        let rec all offset =
          match offset = String.length plain with
          | true -> Lwt.return_ok ()
          | false -> Lwt.bind (Lwt_unix.write_string socket plain offset (String.length plain - offset)) (fun sent -> all (offset + sent))
        in
        let* written = Lwt.catch (fun () -> all 0) (fun _ -> Lwt.return_error ()) in
        Result.fold ~ok:(fun () -> down channel) ~error:(fun () -> Lwt.return_unit) written
  in
  Lwt.finalize
    (fun () -> Lwt.join [ up channel (Bytes.create 16384); down channel ])
    (fun () ->
      let* () = quietly carrier.close in
      quietly (fun () -> Lwt_unix.close socket))

let direct socket =
  let input = Lwt_io.of_fd ~mode:Lwt_io.input socket and output = Lwt_io.of_fd ~mode:Lwt_io.output socket in
  let lock = Lwt_mutex.create () in
  {
    send =
      (fun frame ->
        Lwt.catch
          (fun () ->
            Lwt_mutex.with_lock lock (fun () ->
                let* () = Lwt_io.BE.write_int32 output (Int32.of_int (String.length frame)) in
                let* () = Lwt_io.write output frame in
                Lwt_io.flush output))
          (fun _ -> Lwt.return_unit));
    receive =
      (fun () ->
        Lwt.catch
          (fun () ->
            let* length = Lwt_io.BE.read_int32 input in
            match Int32.to_int length with
            | length when length >= 0 && length <= 1_048_576 ->
                let buffer = Bytes.create length in
                let+ () = Lwt_io.read_into_exactly input buffer 0 length in
                Some (Bytes.to_string buffer)
            | _ -> Lwt.return_none)
          (fun _ -> Lwt.return_none));
    close = (fun () -> Lwt.catch (fun () -> Lwt_unix.close socket) (fun _ -> Lwt.return_unit));
  }

let describe = function
  | Silent -> "the other core closed before it said hello"
  | Stranger who -> "the other side is not a live device of this account: " ^ who
  | Sealing Bad_point -> "the other side's key is not usable"
  | Sealing Forged -> "a frame was changed on the way"
  | Sealing Exhausted -> "the stream's counter ran out"
