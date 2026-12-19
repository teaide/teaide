open Jsonkit.Primitives

type error = { at : string; expected : string } [@@deriving json]

let field name json =
  match Derived.read (Derived.Keyed.of_json Derived.Foreign.of_json) json with
  | Ok (Derived.Keyed.Keyed fields) ->
      Option.to_result ~none:(`Cloud_wire { at = name; expected = "a value" })
        (Option.map Derived.Foreign.given (List.assoc_opt name fields))
  | Error _ -> Error (`Cloud_wire { at = name; expected = "an object around it" })

let string name json =
  Result.bind (field name json) (function `String text -> Ok text | _ -> Error (`Cloud_wire { at = name; expected = "a string" }))

let number name json =
  Result.bind (field name json) (function
    | `Int whole -> Ok (float_of_int whole)
    | `Float real -> Ok real
    | _ -> Error (`Cloud_wire { at = name; expected = "a number" }))

let of_base64url text = Base64.decode ~pad:false ~alphabet:Base64.uri_safe_alphabet text

let octets name json =
  Result.bind (string name json) (fun text ->
      Result.map_error (fun (`Msg _) -> `Cloud_wire { at = name; expected = "unpadded base64url" }) (of_base64url text))

let list name item json =
  Result.bind (field name json) (function
    | `List items -> List.fold_right (fun json rest -> Result.bind rest (fun rest -> Result.map (fun one -> one :: rest) (item json))) items (Ok [])
    | _ -> Error (`Cloud_wire { at = name; expected = "a list" }))

let parsed name ~expected parse read = Result.bind read (fun raw -> Option.to_result ~none:(`Cloud_wire { at = name; expected }) (parse raw))
let base64url octets = Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet octets
let encoded octets = `String (base64url octets)
let json_of_error error = (error_to_json error :> Yojson.Safe.t)

let error_of_json json =
  match Derived.read error_of_json json with
  | Ok error -> Ok error
  | Error _ -> Result.bind (string "at" json) (fun at -> Result.map (fun expected -> { at; expected }) (string "expected" json))
