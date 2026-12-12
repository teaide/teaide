type error = { at : string; expected : string }

let field name = function
  | `Assoc fields -> Option.to_result ~none:(`Cloud_wire { at = name; expected = "a value" }) (List.assoc_opt name fields)
  | _ -> Error (`Cloud_wire { at = name; expected = "an object around it" })

let string name json =
  Result.bind (field name json) (function `String text -> Ok text | _ -> Error (`Cloud_wire { at = name; expected = "a string" }))

let number name json =
  Result.bind (field name json) (function
    | `Int whole -> Ok (float_of_int whole)
    | `Float real -> Ok real
    | _ -> Error (`Cloud_wire { at = name; expected = "a number" }))

let octets name json =
  Result.bind (string name json) (fun text ->
      Result.map_error
        (fun (`Msg _) -> `Cloud_wire { at = name; expected = "unpadded base64url" })
        (Base64.decode ~pad:false ~alphabet:Base64.uri_safe_alphabet text))

let list name item json =
  Result.bind (field name json) (function
    | `List items -> List.fold_right (fun json rest -> Result.bind rest (fun rest -> Result.map (fun one -> one :: rest) (item json))) items (Ok [])
    | _ -> Error (`Cloud_wire { at = name; expected = "a list" }))

let parsed name ~expected parse read = Result.bind read (fun raw -> Option.to_result ~none:(`Cloud_wire { at = name; expected }) (parse raw))
let encoded octets = `String (Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet octets)
let json_of_error { at; expected } = `Assoc [ ("at", `String at); ("expected", `String expected) ]
let error_of_json json = Result.bind (string "at" json) (fun at -> Result.map (fun expected -> { at; expected }) (string "expected" json))
