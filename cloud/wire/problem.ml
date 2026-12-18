open Jsonkit.Primitives

type t =
  | Local_off
  | Provider_off of Provider.t
  | No_sso of string
  | Sign_in_unknown
  | Sign_in_expired
  | Sign_in_failed of string
  | Unauthenticated
  | Device_unknown
  | Device_revoked
  | Device_name_taken of Name.t
  | Challenge_unknown
  | Signature_invalid
  | Rate_limited of { retry_after : float }
  | Peer_offline of Device.Id.t
  | Stream_unknown of Stream.Id.t
  | Stream_taken of Stream.Id.t
  | Malformed of Decode.error

let code = function
  | Local_off -> "local_off"
  | Provider_off _ -> "provider_off"
  | No_sso _ -> "no_sso"
  | Sign_in_unknown -> "sign_in_unknown"
  | Sign_in_expired -> "sign_in_expired"
  | Sign_in_failed _ -> "sign_in_failed"
  | Unauthenticated -> "unauthenticated"
  | Device_unknown -> "device_unknown"
  | Device_revoked -> "device_revoked"
  | Device_name_taken _ -> "device_name_taken"
  | Challenge_unknown -> "challenge_unknown"
  | Signature_invalid -> "signature_invalid"
  | Rate_limited _ -> "rate_limited"
  | Peer_offline _ -> "peer_offline"
  | Stream_unknown _ -> "stream_unknown"
  | Stream_taken _ -> "stream_taken"
  | Malformed _ -> "malformed"

type wire = {
  code : string;
  name : string option; [@option] [@drop_default]
  retry_after : float option; [@option] [@drop_default]
  device : string option; [@option] [@drop_default]
  stream : string option; [@option] [@drop_default]
  malformed : Derived.Foreign.t option; [@option] [@drop_default]
  provider : string option; [@option] [@drop_default]
  domain : string option; [@option] [@drop_default]
  report : string option; [@option] [@drop_default]
}
[@@deriving to_json]

let to_json t =
  let details = { code = code t; name = None; retry_after = None; device = None; stream = None; malformed = None; provider = None; domain = None; report = None } in
  let wire =
    match t with
    | Local_off | Sign_in_unknown | Sign_in_expired | Unauthenticated | Device_unknown | Device_revoked | Challenge_unknown | Signature_invalid -> details
    | Provider_off provider -> { details with provider = Some (Provider.to_string provider) }
    | No_sso domain -> { details with domain = Some domain }
    | Sign_in_failed report -> { details with report = Some report }
    | Device_name_taken name -> { details with name = Some (Name.to_string name) }
    | Rate_limited { retry_after } -> { details with retry_after = Some retry_after }
    | Peer_offline device -> { details with device = Some (Device.Id.to_string device) }
    | Stream_unknown stream | Stream_taken stream -> { details with stream = Some (Stream.Id.to_string stream) }
    | Malformed error -> { details with malformed = Some (Derived.Foreign.taken (Decode.json_of_error error)) }
  in
  (wire_to_json wire :> Yojson.Safe.t)

let of_json json =
  Result.bind (Decode.string "code" json) (function
    | "local_off" -> Ok Local_off
    | "provider_off" ->
        Result.bind (Decode.string "provider" json) (fun word ->
            Option.fold ~none:(Error (`Cloud_wire { Decode.at = "provider"; expected = "a provider" })) ~some:(fun provider -> Ok (Provider_off provider)) (Provider.of_string word))
    | "no_sso" -> Result.map (fun domain -> No_sso domain) (Decode.string "domain" json)
    | "sign_in_unknown" -> Ok Sign_in_unknown
    | "sign_in_expired" -> Ok Sign_in_expired
    | "sign_in_failed" -> Result.map (fun report -> Sign_in_failed report) (Decode.string "report" json)
    | "unauthenticated" -> Ok Unauthenticated
    | "device_unknown" -> Ok Device_unknown
    | "device_revoked" -> Ok Device_revoked
    | "device_name_taken" -> Result.map (fun name -> Device_name_taken name) (Name.of_json "name" json)
    | "challenge_unknown" -> Ok Challenge_unknown
    | "signature_invalid" -> Ok Signature_invalid
    | "rate_limited" -> Result.map (fun retry_after -> Rate_limited { retry_after }) (Decode.number "retry_after" json)
    | "peer_offline" -> Result.map (fun device -> Peer_offline device) (Device.Id.of_json "device" json)
    | "stream_unknown" -> Result.map (fun stream -> Stream_unknown stream) (Stream.Id.of_json "stream" json)
    | "stream_taken" -> Result.map (fun stream -> Stream_taken stream) (Stream.Id.of_json "stream" json)
    | "malformed" -> Result.map (fun error -> Malformed error) (Result.bind (Decode.field "malformed" json) Decode.error_of_json)
    | _ -> Error (`Cloud_wire { Decode.at = "code"; expected = "a known problem" }))
