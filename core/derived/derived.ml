type fault = Misshapen | Unknown_case

let read of_json json =
  match of_json (Yojson.Safe.to_basic json) with
  | value -> Ok value
  | exception Jsonkit.Of_json_error (Json_error _) -> Error (`Derived Misshapen)
  | exception Jsonkit.Of_json_error (Unexpected_variant _) -> Error (`Derived Unknown_case)
