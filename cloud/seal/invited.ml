module Derive = Hkdf.Make (Digestif.SHA256)

type t = string

let of_digest digest = Option.map (fun digest -> Derive.extract ~salt:"teaide guest v0" digest) (Cloud_wire.Ident.hex 64 digest)

let proof t = Derive.expand ~prk:t ~info:"teaide guest v0 invited" 32
let key t = Option.get (Cloud_wire.Door.Key.of_octets (Derive.expand ~prk:t ~info:"teaide guest v0 door" 32))
let lock key = Option.get (Cloud_wire.Door.Lock.of_octets Digestif.SHA256.(to_raw_string (digest_string (Cloud_wire.Door.Key.to_octets key))))

let unlocks (door : Cloud_wire.Door.t) key =
  match Eqaf.equal (Cloud_wire.Door.Lock.to_octets door.lock) (Cloud_wire.Door.Lock.to_octets (lock key)) with true -> Some door | false -> None
