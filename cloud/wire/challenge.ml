type t = string
type request = { device : Device.Id.t }

let fresh random = random 32
let octets t = t
let of_octets octets = match String.length octets with 32 -> Some octets | _ -> None
let statement ~device t = "teaide cloud v0 device session\n" ^ Device.Id.to_string device ^ "\n" ^ t
let to_json t = Decode.encoded t
let of_json name json = Decode.parsed name ~expected:"a 32-octet challenge" of_octets (Decode.octets name json)
let request_to_json { device } = `Assoc [ ("device", Device.Id.to_json device) ]
let request_of_json json = Result.map (fun device -> { device }) (Device.Id.of_json "device" json)
