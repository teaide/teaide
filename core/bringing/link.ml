open Lwt.Syntax

type t = { carrier : Cloud.Tunnel.carrier; mutable channel : Cloud_seal.Channel.t; sending : Lwt_mutex.t; receiving : Lwt_mutex.t }
type error = Silent | Garbled of string | Unknown_invite | Sealing of Cloud_seal.Channel.error

let encoded octets = Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet octets
let decoded text = Result.to_option (Base64.decode ~pad:false ~alphabet:Base64.uri_safe_alphabet text)

let said carrier fields hello = carrier.Cloud.Tunnel.send (Yojson.Safe.to_string (`Assoc (fields @ [ ("hello", `String (encoded (Cloud_seal.Channel.Hello.to_octets hello))) ])))

let heard carrier =
  let+ frame = carrier.Cloud.Tunnel.receive () in
  match Option.map (fun text -> try Ok (Yojson.Safe.from_string text) with Yojson.Json_error why -> Error why) frame with
  | None -> Error (`Link Silent)
  | Some (Error why) -> Error (`Link (Garbled why))
  | Some (Ok json) -> (
      let text key = match Yojson.Safe.Util.member key json with `String text -> Some text | _ -> None in
      match Option.bind (Option.bind (text "hello") decoded) Cloud_seal.Channel.Hello.of_octets with
      | None -> Error (`Link (Garbled "no hello"))
      | Some hello -> Ok (text "invite", hello))

let made carrier channel = { carrier; channel; sending = Lwt_mutex.create (); receiving = Lwt_mutex.create () }
let agreed pending role key hello = Result.map_error (fun (`Seal error) -> `Link (Sealing error)) (Cloud_seal.Channel.shared pending role ~secret:key hello)

let opened ~invite ~key carrier =
  let pending, hello = Cloud_seal.Channel.start () in
  let* () = said carrier [ ("invite", `String invite) ] hello in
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
          let+ () = said carrier [] hello in
          Result.map (fun channel -> (invite, made carrier channel)) (agreed pending Answerer key theirs))

let send t plain =
  Lwt_mutex.with_lock t.sending (fun () ->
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
