open Jsonkit.Primitives

type t = { code : string; report : string } [@@deriving json]

let answer code report = Lwt.return_error (to_json { code; report } :> Yojson.Safe.t)
