type t = Dev of Name.t

let provider = function Dev _ -> "dev"
let subject = function Dev name -> Name.to_string name
let of_parts ~provider ~subject = match provider with "dev" -> Option.map (fun name -> Dev name) (Name.of_string subject) | _ -> None
