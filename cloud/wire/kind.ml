type t = Phone | Computer

let to_string = function Phone -> "phone" | Computer -> "computer"
let of_string text = List.find_opt (fun kind -> String.equal (to_string kind) text) [ Phone; Computer ]
let to_json kind = `String (to_string kind)

let of_json name json =
  let refused = Error (`Cloud_wire { Decode.at = name; expected = "phone or computer" }) in
  match Decode.field name json with
  | Error _ | Ok `Null -> Ok None
  | Ok (`String text) -> Option.fold ~none:refused ~some:(fun kind -> Ok (Some kind)) (of_string text)
  | Ok _ -> refused
