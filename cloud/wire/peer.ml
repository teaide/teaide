type t = { device : Device.t; origin : Origin.t; candidates : Candidate.t list }

let to_json { device; origin; candidates } =
  `Assoc [ ("device", Device.to_json device); ("origin", Origin.to_json origin); ("candidates", `List (List.map Candidate.to_json candidates)) ]

let of_json json =
  let ( let* ) = Result.bind in
  let* device = Result.bind (Decode.field "device" json) Device.of_json in
  let* origin = Origin.of_json "origin" json in
  let* candidates = Decode.list "candidates" Candidate.of_json json in
  Ok { device; origin; candidates }
