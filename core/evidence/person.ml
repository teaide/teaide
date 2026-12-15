open Jsonkit.Primitives

type t = { handle : string; name : string } [@@deriving to_json]

let of_steerer (steerer : Protocol.steerer) = { handle = steerer.person; name = steerer.name }

let to_json t = (to_json t :> Yojson.Safe.t)
