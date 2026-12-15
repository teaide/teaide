open Jsonkit.Primitives

type t = { device : Device.Id.t; challenge : Challenge.t; signature : string }
type answer = { session : Session.device Session.t; expires : float }

type wire = { device : string; challenge : Derived.Foreign.t; signature : Derived.Foreign.t } [@@deriving to_json]
type session_answer = { session : string; expires : float } [@@deriving to_json]

let to_json ({ device; challenge; signature } : t) =
  (wire_to_json
     {
       device = Device.Id.to_string device;
       challenge = Derived.Foreign.taken (Challenge.to_json challenge);
       signature = Derived.Foreign.taken (Decode.encoded signature);
     }
    :> Yojson.Safe.t)

let of_json json =
  let ( let* ) = Result.bind in
  let* device = Device.Id.of_json "device" json in
  let* challenge = Challenge.of_json "challenge" json in
  let* signature =
    Decode.parsed "signature" ~expected:"a 64-octet signature" (fun octets -> match String.length octets with 64 -> Some octets | _ -> None) (Decode.octets "signature" json)
  in
  Ok ({ device; challenge; signature } : t)

let answer_to_json ({ session; expires } : answer) =
  (session_answer_to_json { session = Session.to_string session; expires } :> Yojson.Safe.t)

let answer_of_json json =
  Result.bind (Session.device_of_json "session" json) (fun session -> Result.map (fun expires -> ({ session; expires } : answer)) (Decode.number "expires" json))
