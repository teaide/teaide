let rec ty : Schema.ty -> string = function
  | String -> "String"
  | Int -> "Int"
  | Float -> "Float"
  | Option inner -> "Maybe " ^ atom inner
  | List inner -> "List " ^ atom inner
  | Id id -> Names.elm_id id
  | Record name | Variant name -> Names.elm_constructor name
  | Json -> "Decode.Value"

and atom inner =
  match inner with Schema.Option _ | Schema.List _ -> "(" ^ ty inner ^ ")" | _ -> ty inner

let rec decoder : Schema.ty -> string = function
  | String -> "Decode.string"
  | Int -> "Decode.int"
  | Float -> "Decode.float"
  | Option inner -> Printf.sprintf "(Decode.nullable %s)" (decoder inner)
  | List inner -> Printf.sprintf "(Decode.list %s)" (decoder inner)
  | Id id -> Printf.sprintf "(Decode.map %s Decode.string)" (Names.elm_id id)
  | Record name | Variant name -> Names.elm_field name ^ "Decoder"
  | Json -> "Decode.value"

let rec encoder : Schema.ty -> string -> string =
 fun field value ->
  match field with
  | String -> "Encode.string " ^ value
  | Int -> "Encode.int " ^ value
  | Float -> "Encode.float " ^ value
  | Option inner ->
      Printf.sprintf "(Maybe.withDefault Encode.null (Maybe.map (\\present -> %s) %s))"
        (encoder inner "present") value
  | List inner -> Printf.sprintf "(Encode.list (\\item -> %s) %s)" (encoder inner "item") value
  | Id id -> Printf.sprintf "Encode.string (%sToString %s)" (Names.elm_field (Names.ocaml_id id)) value
  | Variant name -> Printf.sprintf "(encode%s %s)" (Names.elm_constructor name) value
  | Record name -> Printf.sprintf "(encode%s %s)" (Names.elm_constructor name) value
  | Json -> value

let record (fields : Schema.field list) =
  match fields with
  | [] -> "{}"
  | fields ->
      Printf.sprintf "{ %s }"
        (String.concat ", "
           (List.map (fun (field : Schema.field) -> Names.elm_field field.name ^ " : " ^ ty field.ty) fields))

let custom name (messages : Schema.message list) extra =
  Printf.sprintf "type %s\n    = %s\n" name
    (String.concat "\n    | "
       (List.map
          (fun (message : Schema.message) -> Names.elm_constructor message.kind ^ " " ^ record message.fields)
          messages
       @ extra))

let field_decoder (field : Schema.field) =
  match field.ty with
  | Option _ -> Printf.sprintf "(Decode.oneOf [ Decode.field %S %s, Decode.succeed Nothing ])" field.name (decoder field.ty)
  | String | Int | Float | List _ | Id _ | Record _ | Variant _ | Json -> Printf.sprintf "(Decode.field %S %s)" field.name (decoder field.ty)

let mapped indent build (fields : Schema.field list) =
  let count = List.length fields in
  let names = List.map (fun (field : Schema.field) -> Names.elm_field field.name) fields in
  if count = 0 then Printf.sprintf "%sDecode.succeed (%s {})\n" indent build
  else if count > 8 then
    Printf.sprintf "%s(Decode.succeed\n%s    (\\%s -> %s { %s })\n%s\n%s)\n" indent indent (String.concat " " names) build
      (String.concat ", " (List.map (fun name -> name ^ " = " ^ name) names))
      (String.concat "\n"
         (List.map
            (fun (field : Schema.field) ->
              Printf.sprintf "%s    |> Decode.map2 (|>) %s" indent (field_decoder field))
            fields))
      indent
  else
    Printf.sprintf "%sDecode.map%s\n%s    (\\%s -> %s { %s })\n%s\n" indent
      (if count = 1 then "" else string_of_int count)
      indent (String.concat " " names) build
      (String.concat ", " (List.map (fun name -> name ^ " = " ^ name) names))
      (String.concat "\n"
         (List.map
            (fun (field : Schema.field) ->
              Printf.sprintf "%s    %s" indent (field_decoder field))
            fields))

let kind_decoder name result (messages : Schema.message list) fallback =
  Printf.sprintf "%s : String -> Decode.Decoder %s\n%s messageKind =\n    case messageKind of\n%s        _ ->\n            %s\n" name
    result name
    (String.concat ""
       (List.map
          (fun (message : Schema.message) ->
            Printf.sprintf "        %S ->\n%s" message.kind
              (mapped "            " (Names.elm_constructor message.kind) message.fields))
          messages))
    fallback

let module_ (schema : Schema.t) =
  let ids =
    List.concat_map
      (fun id ->
        let name = Names.elm_id id and to_string = Names.elm_field (Names.ocaml_id id) ^ "ToString" in
        [
          Printf.sprintf "type %s\n    = %s String\n" name name;
          Printf.sprintf "%s : %s -> String\n%s (%s value) =\n    value\n" to_string name to_string name;
        ])
      schema.ids
  in
  let records =
    List.concat_map
      (fun (record_ : Schema.record) ->
        let name = Names.elm_constructor record_.name and decoder_name = Names.elm_field record_.name ^ "Decoder" in
        [
          Printf.sprintf "type alias %s =\n    %s\n" name (record record_.fields);
          Printf.sprintf "%s : Decode.Decoder %s\n%s =\n%s" decoder_name name decoder_name
            (mapped "    " "" record_.fields);
        ])
      schema.records
  in
  let variants =
    List.concat_map
      (fun (variant : Schema.variant) ->
        let name = Names.elm_constructor variant.name and decoder_name = Names.elm_field variant.name ^ "Decoder" in
        let constructor (case : Schema.case) = Names.elm_constructor case.constructor in
        [
          Printf.sprintf "type %s\n    = %s\n" name
            (String.concat "\n    | "
               (List.map
                  (fun (case : Schema.case) ->
                    match case.carries with
                    | Bare -> constructor case
                    | Value carried -> constructor case ^ " " ^ atom carried
                    | Fields (first, rest) -> constructor case ^ " " ^ record (first :: rest))
                  variant.cases));
          Printf.sprintf
            "%s : Decode.Decoder %s\n%s =\n    constructorDecoder\n        |> Decode.andThen\n            (\\constructor ->\n                case constructor of\n%s                    _ ->\n                        Decode.fail (\"unknown %s \" ++ constructor)\n            )\n"
            decoder_name name decoder_name
            (String.concat ""
               (List.map
                  (fun (case : Schema.case) ->
                    Printf.sprintf "                    %S ->\n%s\n" case.tag
                      (match case.carries with
                      | Bare -> "                        Decode.succeed " ^ constructor case ^ "\n"
                      | Value carried ->
                          Printf.sprintf "                        Decode.map %s (Decode.index 1 %s)\n" (constructor case) (decoder carried)
                      | Fields (first, rest) ->
                          Printf.sprintf "                        Decode.index 1\n                            (%s                            )\n"
                            (String.trim (mapped "                            " (constructor case) (first :: rest)) ^ "\n")))
                  variant.cases))
            variant.name;
        ])
      schema.variants
  in
  let reachable =
    let rec named : Schema.ty -> string list -> string list =
     fun ty seen_now ->
      match ty with
      | Option inner | List inner -> named inner seen_now
      | String | Int | Float | Id _ | Json -> seen_now
      | Record name | Variant name when List.mem name seen_now -> seen_now
      | Record name ->
          List.fold_left
            (fun found (field : Schema.field) -> named field.ty found)
            (name :: seen_now)
            (List.concat_map (fun (record_ : Schema.record) -> if record_.name = name then record_.fields else []) schema.records)
      | Variant name ->
          List.fold_left
            (fun found (case : Schema.case) ->
              match case.carries with
              | Bare -> found
              | Value carried -> named carried found
              | Fields (first, rest) -> List.fold_left (fun found (field : Schema.field) -> named field.ty found) found (first :: rest))
            (name :: seen_now)
            (List.concat_map (fun (variant : Schema.variant) -> if variant.name = name then variant.cases else []) schema.variants)
    in
    List.fold_left
      (fun found (message : Schema.message) -> List.fold_left (fun found (field : Schema.field) -> named field.ty found) found message.fields)
      [] (List.map Schema.message_of_command schema.commands)
  in
  let carried = List.filter (fun (variant : Schema.variant) -> List.mem variant.name reachable) schema.variants in
  let variant_encoders =
    List.map
      (fun (variant : Schema.variant) ->
        let name = Names.elm_constructor variant.name in
        Printf.sprintf "encode%s : %s -> Encode.Value\nencode%s value =\n    case value of\n%s" name name name
          (String.concat ""
             (List.map
                (fun (case : Schema.case) ->
                  let constructor = Names.elm_constructor case.constructor in
                  match case.carries with
                  | Bare -> Printf.sprintf "        %s ->\n            Encode.string %S\n\n" constructor case.tag
                  | Value carried ->
                      Printf.sprintf "        %s carried ->\n            Encode.list identity [ Encode.string %S, %s ]\n\n" constructor
                        case.tag (encoder carried "carried")
                  | Fields (first, rest) ->
                      Printf.sprintf "        %s fields ->\n            Encode.list identity [ Encode.string %S, Encode.object [ %s ] ]\n\n" constructor case.tag
                        (String.concat ", "
                           (List.map
                              (fun (field : Schema.field) ->
                                Printf.sprintf "( %S, %s )" field.name (encoder field.ty ("fields." ^ Names.elm_field field.name)))
                              (first :: rest))))
                variant.cases)))
      carried
  in
  let sent = List.filter (fun (record_ : Schema.record) -> List.mem record_.name reachable) schema.records in
  let record_encoders =
    List.map
      (fun (record_ : Schema.record) ->
        let name = Names.elm_constructor record_.name in
        Printf.sprintf "encode%s : %s -> Encode.Value\nencode%s value =\n    Encode.object [ %s ]\n" name name name
          (String.concat ", "
             (List.map
                (fun (field : Schema.field) -> Printf.sprintf "( %S, %s )" field.name (encoder field.ty ("value." ^ Names.elm_field field.name)))
                record_.fields)))
      sent
  in
  let command_case (message : Schema.message) =
    Printf.sprintf
      "        %s payload ->\n            Encode.object\n                [ ( \"kind\", Encode.string %S )\n                , ( \"payload\", Encode.object [ %s ] )\n                ]\n"
      (Names.elm_constructor message.kind)
      message.kind
      (String.concat ", "
         (List.map
            (fun (field : Schema.field) ->
              Printf.sprintf "( %S, %s )" field.name (encoder field.ty ("payload." ^ Names.elm_field field.name)))
            message.fields))
  in
  String.concat "\n"
    ([
       "module Protocol exposing (..)";
       "";
       "{-| Generated from protocol/schema; do not edit. -}";
       "";
       "import Json.Decode as Decode";
       "import Json.Encode as Encode";
       "";
     ]
    @ [
        "{-| The name of the constructor a value is written with: `\"quiet\"`, or the first of `[\"cover\", {…}]`. -}";
        "constructorDecoder : Decode.Decoder String";
        "constructorDecoder =";
        "    Decode.oneOf [ Decode.string, Decode.index 0 Decode.string ]";
        "";
      ]
    @ ids @ records @ variants @ variant_encoders @ record_encoders
    @ [
        "type alias Event =\n    { seq : Int, ts : Float, session : SessionId, body : Body }\n";
        custom "Body" schema.events [ "Unknown String" ];
        custom "Command" (List.map Schema.message_of_command schema.commands) [];
        custom "Reply" schema.replies [];
        "type Inbound\n    = Logged Event\n    | Replied Reply\n";
        "inboundDecoder : Decode.Decoder Inbound\ninboundDecoder =\n    Decode.oneOf\n        [ Decode.map Logged (Decode.field \"event\" eventDecoder)\n        , Decode.map Replied (Decode.field \"reply\" (Decode.field \"kind\" Decode.string |> Decode.andThen (\\kind -> Decode.field \"payload\" (replyDecoder kind))))\n        ]\n";
        "eventDecoder : Decode.Decoder Event\neventDecoder =\n    Decode.map4 Event\n        (Decode.field \"seq\" Decode.int)\n        (Decode.field \"ts\" Decode.float)\n        (Decode.field \"session\" (Decode.map SessionId Decode.string))\n        (Decode.field \"kind\" Decode.string |> Decode.andThen (\\kind -> Decode.field \"payload\" (bodyDecoder kind)))\n";
        kind_decoder "bodyDecoder" "Body" schema.events "Decode.succeed (Unknown messageKind)";
        kind_decoder "replyDecoder" "Reply" schema.replies "Decode.fail (\"unknown reply \" ++ messageKind)";
        "encodeCommand : Command -> Encode.Value\nencodeCommand command =\n    case command of\n"
        ^ String.concat "" (List.map command_case (List.map Schema.message_of_command schema.commands));
      ])
