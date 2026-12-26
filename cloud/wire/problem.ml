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
  | Sign_ins_full of { retry_after : float }
  | Peer_offline of Device.Id.t
  | Stream_unknown of Stream.Id.t
  | Stream_taken of Stream.Id.t
  | Malformed of Decode.error
  | Door_closed
  | Domain_taken of Domain.t
  | No_company
  | Not_admin
  | Outside_company of { domain : Domain.t; signed : Email.t option }
  | Sign_in_stale
  | Pass_unknown
  | Streams_full

(** The word a problem is coded by on the wire. *)
module Code = struct
  type t =
    | Local_off [@name "local_off"]
    | Provider_off [@name "provider_off"]
    | No_sso [@name "no_sso"]
    | Sign_in_unknown [@name "sign_in_unknown"]
    | Sign_in_expired [@name "sign_in_expired"]
    | Sign_in_failed [@name "sign_in_failed"]
    | Unauthenticated [@name "unauthenticated"]
    | Device_unknown [@name "device_unknown"]
    | Device_revoked [@name "device_revoked"]
    | Device_name_taken [@name "device_name_taken"]
    | Challenge_unknown [@name "challenge_unknown"]
    | Signature_invalid [@name "signature_invalid"]
    | Rate_limited [@name "rate_limited"]
    | Sign_ins_full [@name "sign_ins_full"]
    | Peer_offline [@name "peer_offline"]
    | Stream_unknown [@name "stream_unknown"]
    | Stream_taken [@name "stream_taken"]
    | Malformed [@name "malformed"]
    | Door_closed [@name "door_closed"]
    | Domain_taken [@name "domain_taken"]
    | No_company [@name "no_company"]
    | Not_admin [@name "not_admin"]
    | Outside_company [@name "outside_company"]
    | Sign_in_stale [@name "sign_in_stale"]
    | Pass_unknown [@name "pass_unknown"]
    | Streams_full [@name "streams_full"]
  [@@deriving json] [@@compact_variants]
end

let coded : t -> Code.t = function
  | Local_off -> Local_off
  | Provider_off _ -> Provider_off
  | No_sso _ -> No_sso
  | Sign_in_unknown -> Sign_in_unknown
  | Sign_in_expired -> Sign_in_expired
  | Sign_in_failed _ -> Sign_in_failed
  | Unauthenticated -> Unauthenticated
  | Device_unknown -> Device_unknown
  | Device_revoked -> Device_revoked
  | Device_name_taken _ -> Device_name_taken
  | Challenge_unknown -> Challenge_unknown
  | Signature_invalid -> Signature_invalid
  | Rate_limited _ -> Rate_limited
  | Sign_ins_full _ -> Sign_ins_full
  | Peer_offline _ -> Peer_offline
  | Stream_unknown _ -> Stream_unknown
  | Stream_taken _ -> Stream_taken
  | Malformed _ -> Malformed
  | Door_closed -> Door_closed
  | Domain_taken _ -> Domain_taken
  | No_company -> No_company
  | Not_admin -> Not_admin
  | Outside_company _ -> Outside_company
  | Sign_in_stale -> Sign_in_stale
  | Pass_unknown -> Pass_unknown
  | Streams_full -> Streams_full

let code t = Derived.Word.said Code.to_json (coded t)

type wire = {
  code : Code.t;
  name : string option; [@option] [@drop_default]
  retry_after : float option; [@option] [@drop_default]
  device : string option; [@option] [@drop_default]
  stream : string option; [@option] [@drop_default]
  malformed : Derived.Foreign.t option; [@option] [@drop_default]
  provider : string option; [@option] [@drop_default]
  domain : string option; [@option] [@drop_default]
  signed : string option; [@option] [@drop_default]
  report : string option; [@option] [@drop_default]
}
[@@deriving to_json]

let to_json t =
  let details = { code = coded t; name = None; retry_after = None; device = None; stream = None; malformed = None; provider = None; domain = None; signed = None; report = None } in
  let wire =
    match t with
    | Local_off | Sign_in_unknown | Sign_in_expired | Unauthenticated | Device_unknown | Device_revoked | Challenge_unknown | Signature_invalid | Door_closed | No_company | Not_admin | Sign_in_stale | Pass_unknown
    | Streams_full ->
        details
    | Provider_off provider -> { details with provider = Some (Provider.to_string provider) }
    | No_sso domain -> { details with domain = Some domain }
    | Domain_taken domain -> { details with domain = Some (Domain.to_string domain) }
    | Outside_company { domain; signed } -> { details with domain = Some (Domain.to_string domain); signed = Option.map Email.to_string signed }
    | Sign_in_failed report -> { details with report = Some report }
    | Device_name_taken name -> { details with name = Some (Name.to_string name) }
    | Rate_limited { retry_after } | Sign_ins_full { retry_after } -> { details with retry_after = Some retry_after }
    | Peer_offline device -> { details with device = Some (Device.Id.to_string device) }
    | Stream_unknown stream | Stream_taken stream -> { details with stream = Some (Stream.Id.to_string stream) }
    | Malformed error -> { details with malformed = Some (Derived.Foreign.taken (Decode.json_of_error error)) }
  in
  (wire_to_json wire :> Yojson.Safe.t)

let of_json json =
  Result.bind (Decode.parsed "code" ~expected:"a known problem" (Derived.Word.read Code.of_json) (Decode.string "code" json)) (function
    | Code.Local_off -> Ok Local_off
    | Provider_off ->
        Result.bind (Decode.string "provider" json) (fun word ->
            Option.fold ~none:(Error (`Cloud_wire { Decode.at = "provider"; expected = "a provider" })) ~some:(fun provider -> Ok (Provider_off provider)) (Provider.of_string word))
    | No_sso -> Result.map (fun domain -> No_sso domain) (Decode.string "domain" json)
    | Sign_in_unknown -> Ok Sign_in_unknown
    | Sign_in_expired -> Ok Sign_in_expired
    | Sign_in_failed -> Result.map (fun report -> Sign_in_failed report) (Decode.string "report" json)
    | Unauthenticated -> Ok Unauthenticated
    | Device_unknown -> Ok Device_unknown
    | Device_revoked -> Ok Device_revoked
    | Device_name_taken -> Result.map (fun name -> Device_name_taken name) (Name.of_json "name" json)
    | Challenge_unknown -> Ok Challenge_unknown
    | Signature_invalid -> Ok Signature_invalid
    | Rate_limited -> Result.map (fun retry_after -> Rate_limited { retry_after }) (Decode.number "retry_after" json)
    | Sign_ins_full -> Result.map (fun retry_after -> Sign_ins_full { retry_after }) (Decode.number "retry_after" json)
    | Peer_offline -> Result.map (fun device -> Peer_offline device) (Device.Id.of_json "device" json)
    | Stream_unknown -> Result.map (fun stream -> Stream_unknown stream) (Stream.Id.of_json "stream" json)
    | Stream_taken -> Result.map (fun stream -> Stream_taken stream) (Stream.Id.of_json "stream" json)
    | Malformed -> Result.map (fun error -> Malformed error) (Result.bind (Decode.field "malformed" json) Decode.error_of_json)
    | Door_closed -> Ok Door_closed
    | Domain_taken -> Result.map (fun domain -> Domain_taken domain) (Domain.of_json "domain" json)
    | No_company -> Ok No_company
    | Not_admin -> Ok Not_admin
    | Outside_company ->
        Result.map
          (fun domain -> Outside_company { domain; signed = Result.to_option (Email.of_json "signed" json) })
          (Domain.of_json "domain" json)
    | Sign_in_stale -> Ok Sign_in_stale
    | Pass_unknown -> Ok Pass_unknown
    | Streams_full -> Ok Streams_full)
