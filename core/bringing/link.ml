open Jsonkit.Primitives
open Lwt.Syntax

type t = { carrier : Cloud.Tunnel.carrier; mutable channel : Cloud_seal.Channel.t; sending : Lwt_mutex.t; receiving : Lwt_mutex.t }
type error = Silent | Garbled of string | Unknown_invite | Sealing of Cloud_seal.Channel.error

let encoded octets = Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet octets
let decoded text = Result.to_option (Base64.decode ~pad:false ~alphabet:Base64.uri_safe_alphabet text)

type greeting = { invite : string option; [@option] [@drop_default] hello : string } [@@deriving to_json]

module Heard = struct
  open Derived.Lenient
  type t = { invite : string option; [@option] hello : string option [@option] } [@@deriving of_json]
end

let said carrier invite hello =
  let greeting = greeting_to_json { invite; hello = encoded (Cloud_seal.Channel.Hello.to_octets hello) } in
  carrier.Cloud.Tunnel.send (Yojson.Basic.to_string greeting)

let heard carrier =
  let+ frame = carrier.Cloud.Tunnel.receive () in
  match Option.map (fun text -> try Ok (Yojson.Safe.from_string text) with Yojson.Json_error why -> Error why) frame with
  | None -> Error (`Link Silent)
  | Some (Error why) -> Error (`Link (Garbled why))
  | Some (Ok json) -> (
      match Derived.read Heard.of_json json with
      | Error _ -> Error (`Link (Garbled "no hello"))
      | Ok { invite; hello } ->
          Option.to_result ~none:(`Link (Garbled "no hello"))
            (Option.map (fun hello -> (invite, hello)) (Option.bind (Option.bind hello decoded) Cloud_seal.Channel.Hello.of_octets)))

let made carrier channel = { carrier; channel; sending = Lwt_mutex.create (); receiving = Lwt_mutex.create () }
let agreed pending role key hello = Result.map_error (fun (`Seal error) -> `Link (Sealing error)) (Cloud_seal.Channel.shared pending role ~secret:key hello)

let opened ~invite ~key carrier =
  let pending, hello = Cloud_seal.Channel.start () in
  let* () = said carrier (Some invite) hello in
  let+ answered = heard carrier in
  Result.bind answered (fun (_, theirs) -> Result.map (made carrier) (agreed pending Opener key theirs))

let answered ~keyed carrier =
  let* opening = heard carrier in
  match opening with
  | Error failure -> Lwt.return_error failure
  | Ok (invite, theirs) -> (
      match Option.bind invite (fun invite -> Option.map (fun key -> (invite, key)) (keyed invite)) with
      | None -> Lwt.return_error (`Link Unknown_invite)
      | Some (invite, key) ->
          let pending, hello = Cloud_seal.Channel.start () in
          let+ () = said carrier None hello in
          Result.map (fun channel -> (invite, made carrier channel)) (agreed pending Answerer key theirs))

let send t plain =
  Lwt.protected
  @@ Lwt_mutex.with_lock t.sending (fun () ->
      match Cloud_seal.Channel.seal t.channel plain with
      | Error _ -> t.carrier.close ()
      | Ok (channel, sealed) ->
          t.channel <- channel;
          t.carrier.send (encoded sealed))

let receive t =
  Lwt_mutex.with_lock t.receiving (fun () ->
      let* frame = t.carrier.receive () in
      match Option.bind frame decoded with
      | None -> Lwt.return_none
      | Some sealed -> (
          match Cloud_seal.Channel.unseal t.channel sealed with
          | Ok (channel, plain) ->
              t.channel <- channel;
              Lwt.return_some plain
          | Error _ ->
              let+ () = t.carrier.close () in
              None))

let close t = t.carrier.close ()

let describe = function
  | Silent -> "the other side closed before it said hello"
  | Garbled why -> "the hello was garbled: " ^ why
  | Unknown_invite -> "no live invite has that id here"
  | Sealing Bad_point -> "the other side's key is not usable"
  | Sealing Forged -> "a frame was forged"
  | Sealing Exhausted -> "the stream ran out of frames"
