type fault = Misshapen | Unknown_case
type 'a arguments = { schema : Yojson.Basic.t; of_json : Yojson.Basic.t -> 'a }

let nothing = { schema = `Assoc [ ("type", `String "object"); ("properties", `Assoc []) ]; of_json = ignore }

let read of_json json =
  match of_json (Yojson.Safe.to_basic json) with
  | value -> Ok value
  | exception Jsonkit.Of_json_error (Json_error _) -> Error (`Derived Misshapen)
  | exception Jsonkit.Of_json_error (Unexpected_variant _) -> Error (`Derived Unknown_case)

let given arguments json =
  match arguments.of_json (Yojson.Safe.to_basic json) with
  | value -> Ok value
  | exception Jsonkit.Of_json_error (Json_error why | Unexpected_variant why) -> Error (`Arguments why)
