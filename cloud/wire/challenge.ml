open Jsonkit.Primitives

type t = string
type request = { device : Device.Id.t }

let fresh random = random 32
let octets t = t
let of_octets octets = match String.length octets with 32 -> Some octets | _ -> None
let statement ~device t = "teaide cloud v0 device session\n" ^ Device.Id.to_string device ^ "\n" ^ t
let to_json t = Decode.encoded t
let of_json name json = Decode.parsed name ~expected:"a 32-octet challenge" of_octets (Decode.octets name json)
type identified = { device : string } [@@deriving to_json]

let request_to_json ({ device } : request) = (identified_to_json { device = Device.Id.to_string device } :> Yojson.Safe.t)

let request_of_json json = Result.map (fun device -> ({ device } : request)) (Device.Id.of_json "device" json)

type issued = { challenge : Derived.Foreign.t } [@@deriving to_json]

let issued_to_json challenge = (issued_to_json { challenge = Derived.Foreign.taken (to_json challenge) } :> Yojson.Safe.t)
let issued_of_json json = of_json "challenge" json
