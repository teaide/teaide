open Jsonkit.Primitives

type t = { code : string; report : string } [@@deriving json]

let given name arguments json =
  Result.map_error
    (fun (`Arguments why) -> (to_json { code = "malformed_arguments"; report = name ^ ": " ^ why } :> Yojson.Safe.t))
    (Derived.given arguments json)

let answer code report = Lwt.return_error (to_json { code; report } :> Yojson.Safe.t)
