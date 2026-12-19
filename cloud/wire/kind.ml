type t = Phone [@name "phone"] | Computer [@name "computer"] [@@deriving json] [@@compact_variants]

let to_string kind = Derived.Word.said to_json kind
let of_string text = Derived.Word.read of_json text
let to_json kind = (to_json kind :> Yojson.Safe.t)

let of_json name json =
  let refused = Error (`Cloud_wire { Decode.at = name; expected = "phone or computer" }) in
  match Decode.field name json with
  | Error _ | Ok `Null -> Ok None
  | Ok (`String text) -> Option.fold ~none:refused ~some:(fun kind -> Ok (Some kind)) (of_string text)
  | Ok _ -> refused
