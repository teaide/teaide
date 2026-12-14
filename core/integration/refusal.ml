open Jsonkit.Primitives

type t = { code : string; report : string } [@@deriving json]
type coded = { code : string } [@@deriving of_json]

let given name arguments json =
  Result.map_error
    (fun (`Arguments why) -> (to_json { code = "malformed_arguments"; report = name ^ ": " ^ why } :> Yojson.Safe.t))
    (Derived.given arguments json)

let shown refusal =
  Result.fold
    ~ok:(fun { code } -> code)
    ~error:(fun (`Derived _) -> match refusal with `String said -> said | _ -> "failed")
    (Derived.read coded_of_json refusal)

let answer code report = Lwt.return_error (to_json { code; report } :> Yojson.Safe.t)
