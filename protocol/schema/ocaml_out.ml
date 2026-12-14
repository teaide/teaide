let rec ty : Schema.ty -> string = function
  | String -> "string"
  | Int -> "int"
  | Float -> "float"
  | Option inner -> ty inner ^ " option"
  | List inner -> ty inner ^ " list"
  | Id id -> Names.ocaml_id id
  | Record name | Variant name -> name
  | Json -> "Yojson.Safe.t"

let rec encoder : Schema.ty -> string = function
  | String -> "(fun value -> `String value)"
  | Int -> "(fun value -> `Int value)"
  | Float -> "(fun value -> `Float value)"
  | Option inner -> Printf.sprintf "(Option.fold ~none:`Null ~some:%s)" (encoder inner)
  | List inner -> Printf.sprintf "(fun values -> `List (List.map %s values))" (encoder inner)
  | Id id -> Printf.sprintf "(fun (%s value) -> `String value)" (Names.ocaml_id_constructor id)
  | Record name | Variant name -> name ^ "_to_json"
  | Json -> "standard"

let rec decoder : Schema.ty -> string = function
  | String -> "string"
  | Int -> "int"
  | Float -> "float"
  | Option inner -> Printf.sprintf "(option %s)" (decoder inner)
  | List inner -> Printf.sprintf "(list %s)" (decoder inner)
  | Record name | Variant name -> name ^ "_parsed"
  | Json -> "(fun json -> Ok json)"
  | Id id ->
      Printf.sprintf "(fun json -> Result.map (fun value -> %s value) (string json))"
        (Names.ocaml_id_constructor id)

let fields_type (fields : Schema.field list) =
  String.concat "; " (List.map (fun (field : Schema.field) -> field.name ^ " : " ^ ty field.ty) fields)

let constructor (message : Schema.message) =
  match message.fields with
  | [] -> Printf.sprintf "  | %s" (Names.ocaml_constructor message.kind)
  | fields -> Printf.sprintf "  | %s of { %s }" (Names.ocaml_constructor message.kind) (fields_type fields)

let case_constructor (case : Schema.case) = String.capitalize_ascii case.constructor

let rec refers : Schema.ty -> bool = function
  | Record _ | Variant _ -> true
  | Option inner | List inner -> refers inner
  | String | Int | Float | Id _ | Json -> false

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

let types (schema : Schema.t) =
  String.concat "\n"
    (List.map
       (fun id ->
         Printf.sprintf "type %s = %s of string [@@unboxed]" (Names.ocaml_id id)
           (Names.ocaml_id_constructor id))
       schema.ids
    @ List.map
        (function
          | Declared_record record -> Printf.sprintf "\ntype %s = { %s }" record.name (fields_type record.fields)
          | Declared_variant variant ->
          Printf.sprintf "\ntype %s = %s" variant.name
            (String.concat " | "
               (List.map
                  (fun (case : Schema.case) ->
                    match case.carries with
                    | Bare -> case_constructor case
                    | Value carried -> case_constructor case ^ " of " ^ ty carried
                    | Fields (first, rest) ->
                        Printf.sprintf "%s of { %s }" (case_constructor case) (fields_type (first :: rest)))
                  variant.cases)))
        (ordered schema)
    @ [
        "";
        "type body =";
        String.concat "\n" (List.map constructor schema.events);
        "";
        "type event = { seq : int; ts : float; session : session_id; body : body }";
        "";
        "type command =";
        String.concat "\n" (List.map constructor (List.map Schema.message_of_command schema.commands));
        "";
        "type reply =";
        String.concat "\n" (List.map constructor schema.replies);
        "";
        "(** A frame from the core: a logged event, or a reply to one client that is not logged. *)";
        "type inbound = Logged of event | Replied of reply";
        "";
      ])

(** Whether a type of the schema carries JSON of any shape, which only [Yojson.Safe] holds without loss. *)
type carrying = Plain | Any_json

let carrying (schema : Schema.t) name =
  let rec carried : Schema.ty -> carrying = function
    | Json -> Any_json
    | String | Int | Float | Id _ -> Plain
    | Option inner | List inner -> carried inner
    | Record name | Variant name -> named name
  and fields given = if List.exists (fun (field : Schema.field) -> carried field.ty = Any_json) given then Any_json else Plain
  and named name =
    match List.find_opt (fun (record : Schema.record) -> record.name = name) schema.records with
    | Some record -> fields record.fields
    | None ->
        Option.fold ~none:Plain
          ~some:(fun (variant : Schema.variant) ->
            fields
              (List.concat_map
                 (fun (case : Schema.case) ->
                   match case.carries with Bare -> [] | Value ty -> [ { Schema.name = "value"; ty } ] | Fields (first, rest) -> first :: rest)
                 variant.cases))
          (List.find_opt (fun (variant : Schema.variant) -> variant.name = name) schema.variants)
  in
  named name

let signature schema =
  types schema
  ^ {|
val event_to_json : event -> Yojson.Safe.t
val event_parsed : Yojson.Safe.t -> (event, [> `Protocol of fault ]) result
val command_to_json : command -> Yojson.Safe.t
val command_parsed : Yojson.Safe.t -> (command, [> `Protocol of fault ]) result
val inbound_to_json : inbound -> Yojson.Safe.t
val reply_parsed : Yojson.Safe.t -> (reply, [> `Protocol of fault ]) result

(** Each type's [_parsed] answers a [result]; its [_to_json] and [_of_json] are what [[@@deriving json]] calls for a
    field of that type, so [_of_json] raises [Jsonkit.Of_json_error]. *)

|}
  ^ String.concat ""
      (List.map
         (fun name ->
           Printf.sprintf "val %s_to_json : %s -> %s\nval %s_parsed : Yojson.Safe.t -> (%s, [> `Protocol of fault ]) result\nval %s_of_json : Yojson.Basic.t -> %s\n" name name
             (match carrying schema name with
             | Any_json -> "Yojson.Safe.t"
             | Plain -> "([> `Null | `Int of int | `Float of float | `String of string | `List of 'json list | `Assoc of (string * 'json) list ] as 'json)")
             name name name name)
         (List.map (fun (variant : Schema.variant) -> variant.name) schema.Schema.variants
         @ List.map (fun (record : Schema.record) -> record.name) schema.records))

let to_json name (messages : Schema.message list) =
  Printf.sprintf "let %s = function\n%s\n" name
    (String.concat "\n"
       (List.map
          (fun (message : Schema.message) ->
            Printf.sprintf "  | %s%s ->\n      (%S, `Assoc [ %s ])"
              (Names.ocaml_constructor message.kind)
              (match message.fields with
              | [] -> ""
              | fields -> Printf.sprintf " { %s }" (String.concat "; " (List.map (fun (field : Schema.field) -> field.name) fields)))
              message.kind
              (String.concat "; "
                 (List.map
                    (fun (field : Schema.field) ->
                      Printf.sprintf "(%S, %s %s)" field.name (encoder field.ty) field.name)
                    message.fields)))
          messages))

let bound (fields : Schema.field list) build =
  List.fold_right
    (fun (field : Schema.field) inner ->
      Printf.sprintf "Result.bind (%s (field %S fields)) (fun %s ->\n      %s)" (decoder field.ty)
        field.name field.name inner)
    fields build

let of_json name (messages : Schema.message list) =
  let case (message : Schema.message) =
    match message.fields with
    | [] -> Printf.sprintf "  | %S, `Assoc _ ->\n      Ok %s" message.kind (Names.ocaml_constructor message.kind)
    | fields ->
        Printf.sprintf "  | %S, `Assoc fields ->\n      %s" message.kind
          (bound fields
             (Printf.sprintf "Ok (%s { %s })"
                (Names.ocaml_constructor message.kind)
                (String.concat "; " (List.map (fun (field : Schema.field) -> field.name) fields))))
  in
  Printf.sprintf
    "let %s kind payload =\n  match (kind, payload) with\n%s\n  | kind, json when List.mem kind [ %s ] -> mismatch kind json\n  | kind, _ -> Error (`Protocol (Unknown_kind { kind }))\n"
    name
    (String.concat "\n" (List.map case messages))
    (String.concat "; " (List.map (fun (message : Schema.message) -> Printf.sprintf "%S" message.kind) messages))

let derived name = Printf.sprintf "\nlet %s_of_json (json : Yojson.Basic.t) = derived %S (%s_parsed (json :> Yojson.Safe.t))\n" name name name

let record_codecs (record : Schema.record) =
  let names = String.concat "; " (List.map (fun (field : Schema.field) -> field.name) record.fields) in
  Printf.sprintf
    "let %s_to_json ({ %s } : %s) =\n  `Assoc [ %s ]\n\nlet %s_parsed = function\n  | `Assoc fields ->\n      %s\n  | json -> mismatch %S json\n%s"
    record.name names record.name
    (String.concat "; "
       (List.map
          (fun (field : Schema.field) -> Printf.sprintf "(%S, %s %s)" field.name (encoder field.ty) field.name)
          record.fields))
    record.name
    (bound record.fields (Printf.sprintf "Ok ({ %s } : %s)" names record.name))
    record.name (derived record.name)

let variant_codecs (variant : Schema.variant) =
  let encoded (case : Schema.case) =
    match case.carries with
    | Bare -> Printf.sprintf "  | %s -> `Assoc [ (\"tag\", `String %S) ]" (case_constructor case) case.tag
    | Value carried ->
        Printf.sprintf "  | %s value -> `Assoc [ (\"tag\", `String %S); (\"value\", %s value) ]" (case_constructor case)
          case.tag (encoder carried)
    | Fields (first, rest) ->
        let fields = first :: rest in
        if List.exists (fun (field : Schema.field) -> field.name = "tag") fields then
          failwith (variant.name ^ "." ^ case.tag ^ ": a field cannot be named tag");
        Printf.sprintf "  | %s { %s } -> `Assoc [ (\"tag\", `String %S); %s ]" (case_constructor case)
          (String.concat "; " (List.map (fun (field : Schema.field) -> field.name) fields))
          case.tag
          (String.concat "; "
             (List.map
                (fun (field : Schema.field) -> Printf.sprintf "(%S, %s %s)" field.name (encoder field.ty) field.name)
                fields))
  in
  let decoded (case : Schema.case) =
    match case.carries with
    | Bare -> Printf.sprintf "        | %S -> Ok %s" case.tag (case_constructor case)
    | Value carried ->
        Printf.sprintf "        | %S -> Result.map (fun value -> %s value) (%s (field \"value\" fields))" case.tag
          (case_constructor case) (decoder carried)
    | Fields (first, rest) ->
        let fields = first :: rest in
        Printf.sprintf "        | %S ->\n            %s" case.tag
          (bound fields
             (Printf.sprintf "Ok (%s { %s })" (case_constructor case)
                (String.concat "; " (List.map (fun (field : Schema.field) -> field.name) fields))))
  in
  Printf.sprintf
    "let %s_to_json = function\n%s\n\nlet %s_parsed = function\n  | `Assoc fields ->\n      Result.bind (string (field \"tag\" fields)) (function\n%s\n        | given -> Error (`Protocol (Unknown_tag { variant = %S; given })))\n  | json -> mismatch %S json\n%s"
    variant.name
    (String.concat "\n" (List.map encoded variant.cases))
    variant.name
    (String.concat "\n" (List.map decoded variant.cases))
    variant.name variant.name (derived variant.name)

let structure schema =
  String.concat "\n"
    [
      types schema;
      {|let field name fields = Option.value ~default:`Null (List.assoc_opt name fields)

let mismatch expected json = Error (`Protocol (Mismatch { expected; got = Yojson.Safe.to_string json }))

let string = function `String value -> Ok value | json -> mismatch "string" json
let int = function `Int value -> Ok value | json -> mismatch "int" json

let float = function
  | `Float value -> Ok value
  | `Int value -> Ok (Float.of_int value)
  | json -> mismatch "float" json

let rec standard : Yojson.Safe.t -> Yojson.Safe.t = function
  | `Float number when not (Float.is_finite number) -> `Null
  | `List items -> `List (List.map standard items)
  | `Assoc members -> `Assoc (List.map (fun (key, value) -> (key, standard value)) members)
  | (`Null | `Bool _ | `Int _ | `Intlit _ | `Float _ | `String _) as json -> json

let derived expected = function Ok value -> value | Error (`Protocol _) -> Jsonkit.of_json_msg_error ("expected " ^ expected)

let option decode = function `Null -> Ok None | json -> Result.map Option.some (decode json)

let list decode = function
  | `List items ->
      List.fold_right
        (fun item rest -> Result.bind (decode item) (fun value -> Result.map (List.cons value) rest))
        items (Ok [])
  | json -> mismatch "list" json
|};
      String.concat "\n" (List.map (function Declared_record record -> record_codecs record | Declared_variant variant -> variant_codecs variant) (ordered schema));
      to_json "body_to_json" schema.events;
      to_json "command_body_to_json" (List.map Schema.message_of_command schema.commands);
      to_json "reply_to_json" schema.replies;
      of_json "body_of_json" schema.events;
      of_json "command_of_json_by_kind" (List.map Schema.message_of_command schema.commands);
      of_json "reply_of_json_by_kind" schema.replies;
      {|let event_to_json { seq; ts; session = Session_id session; body } =
  let kind, payload = body_to_json body in
  `Assoc
    [
      ("seq", `Int seq);
      ("ts", `Float ts);
      ("session", `String session);
      ("kind", `String kind);
      ("payload", payload);
    ]

let event_parsed = function
  | `Assoc fields ->
      Result.bind (int (field "seq" fields)) (fun seq ->
          Result.bind (float (field "ts" fields)) (fun ts ->
              Result.bind (string (field "session" fields)) (fun session ->
                  Result.bind (string (field "kind" fields)) (fun kind ->
                      Result.map
                        (fun body -> { seq; ts; session = Session_id session; body })
                        (body_of_json kind (field "payload" fields))))))
  | json -> mismatch "event" json

let command_to_json command =
  let kind, payload = command_body_to_json command in
  `Assoc [ ("kind", `String kind); ("payload", payload) ]

let command_parsed = function
  | `Assoc fields ->
      Result.bind (string (field "kind" fields)) (fun kind ->
          command_of_json_by_kind kind (field "payload" fields))
  | json -> mismatch "command" json

let reply_parsed = function
  | `Assoc fields ->
      Result.bind (string (field "kind" fields)) (fun kind -> reply_of_json_by_kind kind (field "payload" fields))
  | json -> mismatch "reply" json

let inbound_to_json = function
  | Logged event -> `Assoc [ ("event", event_to_json event) ]
  | Replied reply ->
      let kind, payload = reply_to_json reply in
      `Assoc [ ("reply", `Assoc [ ("kind", `String kind); ("payload", payload) ]) ]
|};
    ]
