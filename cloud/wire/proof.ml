type t = { device : Device.Id.t; challenge : Challenge.t; signature : string }
type answer = { session : Session.device Session.t; expires : float }

let to_json { device; challenge; signature } =
  `Assoc [ ("device", Device.Id.to_json device); ("challenge", Challenge.to_json challenge); ("signature", Decode.encoded signature) ]

let of_json json =
  let ( let* ) = Result.bind in
  let* device = Device.Id.of_json "device" json in
  let* challenge = Challenge.of_json "challenge" json in
  let* signature =
    Decode.parsed "signature" ~expected:"a 64-octet signature" (fun octets -> match String.length octets with 64 -> Some octets | _ -> None) (Decode.octets "signature" json)
  in
  Ok { device; challenge; signature }

let answer_to_json { session; expires } = `Assoc [ ("session", Session.to_json session); ("expires", `Float expires) ]

let answer_of_json json =
  Result.bind (Session.device_of_json "session" json) (fun session -> Result.map (fun expires -> { session; expires }) (Decode.number "expires" json))
