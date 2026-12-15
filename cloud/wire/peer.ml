open Jsonkit.Primitives

type t = { device : Device.t; origin : Origin.t; candidates : Candidate.t list }

type wire = { device : Derived.Foreign.t; origin : string; candidates : Derived.Foreign.t list } [@@deriving to_json]

let to_json ({ device; origin; candidates } : t) =
  (wire_to_json
     {
       device = Derived.Foreign.taken (Device.to_json device);
       origin = Origin.to_string origin;
       candidates = List.map (fun candidate -> Derived.Foreign.taken (Candidate.to_json candidate)) candidates;
     }
    :> Yojson.Safe.t)

let of_json json =
  let ( let* ) = Result.bind in
  let* device = Result.bind (Decode.field "device" json) Device.of_json in
  let* origin = Origin.of_json "origin" json in
  let* candidates = Decode.list "candidates" Candidate.of_json json in
  Ok ({ device; origin; candidates } : t)
