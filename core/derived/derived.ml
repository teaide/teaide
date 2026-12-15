type fault = Misshapen | Unknown_case
module Foreign = struct
  type t = Foreign of Yojson.Basic.t

  let taken (json : Yojson.Safe.t) = Foreign (Yojson.Safe.to_basic json)
  let given (Foreign json) = (json :> Yojson.Safe.t)

  let read of_json (Foreign json) =
    match of_json json with
    | value -> Ok value
    | exception Jsonkit.Of_json_error (Json_error _) -> Error (`Derived Misshapen)
    | exception Jsonkit.Of_json_error (Unexpected_variant _) -> Error (`Derived Unknown_case)

  let of_json json = Foreign json
  let to_json (Foreign json) = json
  let t_jsonschema : Yojson.Basic.t = `Assoc []
end

type 'a arguments = { schema : Yojson.Basic.t; of_json : Yojson.Basic.t -> 'a }

module Words = struct
  type t = string

  let of_string text = match String.trim text with "" -> None | _ -> Some text
  let said words = String.trim words
  let spoken text = Option.bind text (fun text -> Option.map said (of_string text))
  let of_json json = match json with `String text when String.trim text <> "" -> text | _ -> Jsonkit.of_json_error ~json "expected words"
  let to_json words = `String words
  let t_jsonschema = `Assoc [ ("type", `String "string") ]
end

module Number = struct
  type t = Number of int

  let value ~default given = Option.fold ~none:default ~some:(fun (Number number) -> number) given

  let of_json json =
    match json with
    | `Int number -> Number number
    | `Float number when Float.is_integer number -> Number (int_of_float number)
    | `String text -> ( match int_of_string_opt text with Some number -> Number number | None -> Jsonkit.of_json_error ~json "expected an integer")
    | _ -> Jsonkit.of_json_error ~json "expected an integer"

  let to_json (Number number) = `Int number
  let t_jsonschema : Yojson.Basic.t = `Assoc [ ("type", `String "integer") ]
end

module Flag = struct
  type t = On | Off

  let fold ~on ~off given = match given with Some On -> on | Some Off | None -> off

  let of_json json =
    match json with `Bool true | `String "true" -> On | `Bool false | `String "false" -> Off | _ -> Jsonkit.of_json_error ~json "expected true or false"

  let to_json flag = `Bool (match flag with On -> true | Off -> false)
  let t_jsonschema : Yojson.Basic.t = `Assoc [ ("type", `String "boolean") ]
end

module Lines = struct
  type t = Lines of string list

  let of_json json =
    match json with
    | `String text -> Lines (List.filter (fun line -> line <> "") (List.map String.trim (String.split_on_char '\n' text)))
    | `List items -> Lines (List.map (function `String line -> line | json -> Jsonkit.of_json_error ~json "expected a string") items)
    | _ -> Jsonkit.of_json_error ~json "expected strings, or one a line"

  let to_json (Lines lines) = `List (List.map (fun line -> `String line) lines)
  let t_jsonschema : Yojson.Basic.t = `Assoc [ ("type", `String "string") ]
end

module Keys = struct
  type t = Keys of string list

  let of_json json = match json with `Assoc fields -> Keys (List.map fst fields) | _ -> Jsonkit.of_json_error ~json "expected an object"
end

module Empty = struct
  type t = Empty

  let to_json Empty = `Assoc []
end

module Sifted = struct
  type 'a t = Sifted of 'a list

  let of_json item json =
    match json with
    | `List items -> Sifted (List.filter_map (fun json -> match item json with value -> Some value | exception Jsonkit.Of_json_error _ -> None) items)
    | _ -> Jsonkit.of_json_error ~json "expected an array"

  let to_json item (Sifted items) = `List (List.map item items)
end

module Named = struct
  type 'a t = Named of (string * 'a) list

  let of_json value json =
    match json with `Assoc fields -> Named (List.map (fun (key, json) -> (key, value json)) fields) | _ -> Jsonkit.of_json_error ~json "expected an object"

  let to_json value (Named fields) = `Assoc (List.map (fun (key, given) -> (key, value given)) fields)
end

module Texts = struct
  type t = Texts of string list

  let of_json json =
    match json with
    | `String text -> Texts [ text ]
    | `List items -> Texts (List.map (function `String text -> text | json -> Jsonkit.of_json_error ~json "expected a string") items)
    | _ -> Jsonkit.of_json_error ~json "expected strings"

  let to_json (Texts texts) = `List (List.map (fun text -> `String text) texts)
  let t_jsonschema : Yojson.Basic.t = `Assoc [ ("type", `String "array"); ("items", `Assoc [ ("type", `String "string") ]) ]
end

module One_of (Set : sig
  type t

  val all : t list
  val to_string : t -> string
end) =
struct
  type t = One of Set.t

  let to_json (One word) = `String (Set.to_string word)

  let of_json json =
    let named text = List.find_opt (fun word -> String.equal (Set.to_string word) text) Set.all in
    let expected = String.concat " or " (List.map (fun word -> Printf.sprintf "%S" (Set.to_string word)) Set.all) in
    Option.fold
      ~none:(fun () -> Jsonkit.of_json_error ~json ("expected " ^ expected))
      ~some:(fun word () -> One word)
      (match json with `String text -> named text | _ -> None)
      ()

  let t_jsonschema : Yojson.Basic.t = `Assoc [ ("anyOf", `List (List.map (fun word -> `Assoc [ ("const", to_json (One word)) ]) Set.all)) ]
end

let nothing = { schema = `Assoc [ ("type", `String "object"); ("properties", `Assoc []) ]; of_json = ignore }

let read of_json json = Foreign.read of_json (Foreign.taken json)

let parsed of_json text =
  match Yojson.Safe.from_string text with
  | json -> read of_json json
  | exception Yojson.Json_error _ -> Error (`Derived Misshapen)

let given arguments json =
  match arguments.of_json (Yojson.Safe.to_basic json) with
  | value -> Ok value
  | exception Jsonkit.Of_json_error (Json_error why | Unexpected_variant why) -> Error (`Arguments why)

let missing arguments json =
  match (arguments.schema, json) with
  | `Assoc schema, `Assoc given ->
      let absent = function `String key -> ( match List.assoc_opt key given with None | Some `Null -> Some key | Some _ -> None) | _ -> None in
      Option.bind (List.assoc_opt "required" schema) (function `List keys -> List.find_map absent (List.rev keys) | _ -> None)
  | _ -> None

let rec declared : Yojson.Basic.t -> Yojson.Safe.t = function
  | `Assoc fields ->
      `Assoc
        (List.map
           (function
             | "properties", `Assoc properties -> ("properties", `Assoc (List.rev_map (fun (name, schema) -> (name, declared schema)) properties))
             | key, value -> (key, declared value))
           fields)
  | `List items -> `List (List.map declared items)
  | (`Null | `Bool _ | `Int _ | `Float _ | `String _) as plain -> plain
