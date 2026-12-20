(** The interface names the types alone; the structure also says how each is written. *)
type side = Interface | Structure

let rec ty side : Schema.ty -> string = function
  | String -> "string"
  | Int -> "int"
  | Float -> "float"
  | Option inner -> ty side inner ^ " option"
  | List inner -> ty side inner ^ " list"
  | Id id -> Names.ocaml_id id
  | Record name | Variant name -> name
  | Json -> ( match side with Interface -> "Yojson.Safe.t" | Structure -> "Json.t")

let record_type side (fields : Schema.field list) =
  Printf.sprintf "{ %s }"
    (String.concat "; "
       (List.map
          (fun (field : Schema.field) ->
            Printf.sprintf "%s : %s%s" field.name (ty side field.ty)
              (match (side, field.ty) with
              | Structure, Option _ -> " [@option]"
              | Interface, _ | Structure, (String | Int | Float | List _ | Id _ | Record _ | Variant _ | Json) -> ""))
          fields))

(** A variant whose every case is bare, so its values can be listed and compared. *)
type plain = Plain of Schema.variant

let plain (variant : Schema.variant) =
  match List.for_all (fun (case : Schema.case) -> match case.carries with Bare -> true | Value _ | Fields _ -> false) variant.cases with
  | true -> Some (Plain variant)
  | false -> None

(** A record or a variant of the schema, emitted once every type it names is. *)
type declared = Declared_record of Schema.record | Declared_variant of Schema.variant

let ordered (schema : Schema.t) =
  let rec named : Schema.ty -> string list = function
    | Record name | Variant name -> [ name ]
    | Option inner | List inner -> named inner
    | String | Int | Float | Id _ | Json -> []
  in
  let needs = function
    | Declared_record record -> List.concat_map (fun (field : Schema.field) -> named field.ty) record.fields
    | Declared_variant variant ->
        List.concat_map
          (fun (case : Schema.case) ->
            match case.carries with
            | Bare -> []
            | Value carried -> named carried
            | Fields (first, rest) -> List.concat_map (fun (field : Schema.field) -> named field.ty) (first :: rest))
          variant.cases
  in
  let name = function Declared_record record -> record.name | Declared_variant variant -> variant.name in
  let rec emit done_ = function
    | [] -> List.rev done_
    | waiting -> (
        let known = List.map name done_ in
        match List.partition (fun item -> List.for_all (fun needed -> List.mem needed known) (needs item)) waiting with
        | [], stuck -> failwith ("the schema's types refer to each other: " ^ String.concat ", " (List.map name stuck))
        | ready, rest -> emit (List.rev_append ready done_) rest)
  in
  emit [] (List.map (fun record -> Declared_record record) schema.records @ List.map (fun variant -> Declared_variant variant) schema.variants)

let types (schema : Schema.t) side =
  let cases derivers name constructors =
    let written (constructor, carried, tag) =
      Printf.sprintf "  | %s%s%s" constructor
        (Option.fold ~none:"" ~some:(fun carried -> " of " ^ carried) carried)
        (match side with Interface -> "" | Structure -> Printf.sprintf " [@name %S]" tag)
    in
    Printf.sprintf "\ntype %s =\n%s%s" name
      (String.concat "\n" (List.map written constructors))
      (match side with Interface -> "" | Structure -> Printf.sprintf "\n[@@deriving %s] [@@compact_variants]" derivers)
  in
  let messages name given =
    cases "json" name
      (List.map
         (fun (message : Schema.message) ->
           ( Names.ocaml_constructor message.kind,
             (match message.fields with [] -> None | fields -> Some (record_type side fields)),
             message.kind ))
         given)
  in
  let id kind =
    let name = Names.ocaml_id kind and constructor = Names.ocaml_id_constructor kind in
    Printf.sprintf "type %s = %s of string [@@unboxed]" name constructor
    ^
    match side with
    | Interface -> ""
    | Structure ->
        Printf.sprintf
          "\nlet %s_to_json (%s id) = string_to_json id\nlet %s_of_json json = %s (string_of_json json)\nlet %s_jsonschema = `Assoc [ (\"type\", `String \"string\"); (\"description\", `String \"The id of a %s.\") ]\n"
          name constructor name constructor name kind
  in
  let declared = function
    | Declared_record record ->
        Printf.sprintf "\ntype %s = %s%s" record.name (record_type side record.fields)
          (match side with Interface -> "" | Structure -> " [@@deriving json, jsonschema]")
    | Declared_variant variant ->
        cases
          (Option.fold ~none:"json, jsonschema" ~some:(fun (Plain _) -> "json, jsonschema, eq, enumerate") (plain variant))
          variant.name
          (List.map
             (fun (case : Schema.case) ->
               ( String.capitalize_ascii case.constructor,
                 (match case.carries with
                 | Bare -> None
                 | Value carried -> Some (ty side carried)
                 | Fields (first, rest) -> Some (record_type side (first :: rest))),
                 case.tag ))
             variant.cases)
  in
  String.concat "\n"
    (List.map id schema.ids
    @ List.map declared (ordered schema)
    @ [
        messages "body" schema.events;
        "\ntype event = { seq : int; ts : float; session : session_id; body : body }";
        messages "command" (List.map Schema.message_of_command schema.commands);
        messages "reply" schema.replies;
        "\n(** A frame from the core: a logged event, or a reply to one client that is not logged. *)";
        "type inbound = Logged of event | Replied of reply\n";
      ])

let signature (schema : Schema.t) =
  {|(** Any JSON, as a field passes it on: a number JSON cannot write becomes [null]. *)
module Json : sig
  type t = Yojson.Safe.t

  val of_json : Yojson.Basic.t -> t
  val to_json : t -> Yojson.Basic.t
  val t_jsonschema : Yojson.Basic.t
end

|}
  ^ types schema Interface
  ^ {|
val event_to_json : event -> Yojson.Safe.t
val event_parsed : Yojson.Safe.t -> (event, [> `Protocol of fault ]) result
val command_to_json : command -> Yojson.Safe.t
val command_parsed : Yojson.Safe.t -> (command, [> `Protocol of fault ]) result

(** The command of this kind whose payload this is. *)
val command_of_kind : kind:string -> Yojson.Safe.t -> (command, [> `Protocol of fault ]) result

(** The word a command is sent under, such as ["browser.look"]. *)
val command_kind : command -> string

(** What a command carries under its word. *)
val command_payload : command -> Yojson.Safe.t

(** The word an event is logged under, such as ["browser.pinned"]. *)
val event_kind : event -> string

val inbound_to_json : inbound -> Yojson.Safe.t
val reply_to_json : reply -> Yojson.Safe.t
val reply_payload : reply -> Yojson.Safe.t
val reply_parsed : Yojson.Safe.t -> (reply, [> `Protocol of fault ]) result

(** The JSON Schema of every command's payload, by the command's kind. *)
val command_payloads : (string * Yojson.Basic.t) list

(** Each type's [_parsed] answers a [result]; its [_to_json], [_of_json] and [_jsonschema] are what [[@@deriving json,
    jsonschema]] calls for a field of that type, so [_of_json] raises [Jsonkit.Of_json_error]. A variant's [_name] is the
    word its constructor is written with. *)

|}
  ^ String.concat ""
      (List.map
         (fun kind ->
           let name = Names.ocaml_id kind in
           Printf.sprintf "val %s_to_json : %s -> Yojson.Basic.t\nval %s_of_json : Yojson.Basic.t -> %s\nval %s_jsonschema : Yojson.Basic.t\n" name name
             name name name)
         schema.ids
      @ List.map
          (fun name ->
            Printf.sprintf
              "val %s_to_json : %s -> Yojson.Basic.t\nval %s_parsed : Yojson.Safe.t -> (%s, [> `Protocol of fault ]) result\nval %s_of_json : Yojson.Basic.t -> %s\nval %s_jsonschema : Yojson.Basic.t\n"
              name name name name name name name)
          (List.map (fun (variant : Schema.variant) -> variant.name) schema.variants
          @ List.map (fun (record : Schema.record) -> record.name) schema.records)
      @ List.map (fun (variant : Schema.variant) -> Printf.sprintf "val %s_name : %s -> string\n" variant.name variant.name) schema.variants
      @ List.filter_map
          (fun variant ->
            Option.map
              (fun (Plain { name; _ }) -> Printf.sprintf "val equal_%s : %s -> %s -> bool\nval all_of_%s : %s list\n" name name name name name)
              (plain variant))
          schema.variants)

let structure (schema : Schema.t) =
  let shape name (messages : Schema.message list) =
    let bare, carrying = List.partition (fun (message : Schema.message) -> List.is_empty message.fields) messages in
    let kinds shape = function
      | [] -> ""
      | messages ->
          Printf.sprintf "  | %s -> Some %s\n" (String.concat " | " (List.map (fun (message : Schema.message) -> Printf.sprintf "%S" message.kind) messages)) shape
    in
    Printf.sprintf "let %s_shape = function\n%s%s  | _ -> None\n" name (kinds "Bare" bare) (kinds "Carrying" carrying)
  in
  let commands = List.map (fun (command : Schema.command) -> (String.lowercase_ascii (Names.ocaml_constructor command.kind), command)) schema.commands in
  String.concat "\n"
    [
      {|open Jsonkit.Primitives

module Json = struct
  type t = Yojson.Safe.t

  let of_json json = (json : Yojson.Basic.t :> t)

  let rec to_json : t -> Yojson.Basic.t = function
    | `Float number when not (Float.is_finite number) -> `Null
    | `Intlit digits -> `Float (float_of_string digits)
    | `List items -> `List (List.map to_json items)
    | `Assoc members -> `Assoc (List.map (fun (key, value) -> (key, to_json value)) members)
    | (`Null | `Bool _ | `Int _ | `Float _ | `String _) as plain -> plain

  let t_jsonschema = `Assoc [ ("description", `String "Any JSON.") ]
end
|};
      types schema Structure;
      "(** The payload of each command as a record, for its schema alone. *)\nmodule Payload = struct\n  [@@@warning \"-unused-field\"]\n";
      String.concat "\n"
        (List.filter_map
           (fun (name, (command : Schema.command)) ->
             match command.fields with
             | [] -> None
             | fields -> Some (Printf.sprintf "  type %s = %s [@@deriving jsonschema]" name (record_type Structure fields)))
           commands);
      "end\n";
      Printf.sprintf "let command_payloads =\n  [\n%s\n  ]\n"
        (String.concat "\n"
           (List.map
              (fun (name, (command : Schema.command)) ->
                Printf.sprintf "    (%S, %s);" command.kind
                  (match command.fields with
                  | [] -> {|`Assoc [ ("type", `String "object"); ("properties", `Assoc []) ]|}
                  | _ :: _ -> Printf.sprintf "Payload.%s_jsonschema" name))
              commands));
      "(** Whether a message of a kind carries a payload. *)\ntype shape = Bare | Carrying\n";
      shape "body" schema.events;
      shape "command" (List.map Schema.message_of_command schema.commands);
      shape "reply" schema.replies;
      {|type logged = { seq : int; ts : float; session : session_id; kind : string; payload : Jsonkit.t } [@@deriving json]
type message = { kind : string; payload : Jsonkit.t } [@@deriving json]
type frame = { event : logged option; [@option] [@drop_default] reply : message option [@option] [@drop_default] } [@@deriving to_json]

(** A message as its type is written: the kind as the constructor, the payload as what it carries. *)
type routed = Routed of Jsonkit.unknown_variant_case [@catch_all] [@@deriving json] [@@compact_variants]

let message_of json =
  let (Routed { tag; payload }) = routed_of_json json in
  { kind = tag; payload = (match payload with Some [ fields ] -> fields | Some _ | None -> `Assoc []) }

let read ~about of_json json =
  match of_json json with
  | value -> Ok value
  | exception Jsonkit.Of_json_error (Json_error report | Unexpected_variant report) -> Error (`Protocol (Misshapen { report = about ^ report }))

let routed of_json shape { kind; payload } =
  let given carried = read ~about:(kind ^ ": ") of_json (routed_to_json (Routed { tag = kind; payload = carried })) in
  match (shape kind, payload) with
  | None, _ -> Error (`Protocol (Unknown_kind { kind }))
  | Some Bare, `Assoc _ -> given None
  | Some Carrying, `Assoc _ -> given (Some [ payload ])
  | Some (Bare | Carrying), _ -> Error (`Protocol (Misshapen { report = kind ^ ": the payload is not an object" }))

let logged { seq; ts; session; body } =
  let { kind; payload } = message_of (body_to_json body) in
  { seq; ts; session; kind; payload }

let event_to_json event = Json.of_json (logged_to_json (logged event))

let event_parsed json =
  Result.bind (read ~about:"event: " logged_of_json (Json.to_json json)) (fun ({ seq; ts; session; kind; payload } : logged) ->
      Result.map (fun body -> { seq; ts; session; body }) (routed body_of_json body_shape { kind; payload }))

let command_kind command = (message_of (command_to_json command)).kind
let command_payload command = Json.of_json (message_of (command_to_json command)).payload
let event_kind event = (message_of (body_to_json event.body)).kind
let command_to_json command = Json.of_json (message_to_json (message_of (command_to_json command)))
let command_parsed json = Result.bind (read ~about:"command: " message_of_json (Json.to_json json)) (routed command_of_json command_shape)
let command_of_kind ~kind payload = routed command_of_json command_shape { kind; payload = Json.to_json payload }
let reply_payload reply = Json.of_json (message_of (reply_to_json reply)).payload
let reply_parsed json = Result.bind (read ~about:"reply: " message_of_json (Json.to_json json)) (routed reply_of_json reply_shape)

let inbound_to_json inbound =
  Json.of_json
    (frame_to_json
       (match inbound with
       | Logged event -> { event = Some (logged event); reply = None }
       | Replied reply -> { event = None; reply = Some (message_of (reply_to_json reply)) }))

let reply_to_json reply = Json.of_json (message_to_json (message_of (reply_to_json reply)))
|};
      String.concat ""
        (List.map
           (fun declared ->
             let name = match declared with Declared_record record -> record.name | Declared_variant variant -> variant.name in
             Printf.sprintf "let %s_parsed json = read ~about:\"%s: \" %s_of_json (Json.to_json json)\n" name name name)
           (ordered schema)
        @ List.map (fun (variant : Schema.variant) -> Printf.sprintf "let %s_name value = (message_of (%s_to_json value)).kind\n" variant.name variant.name) schema.variants);
    ]
