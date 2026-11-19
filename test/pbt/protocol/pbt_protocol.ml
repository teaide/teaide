open QCheck2

let schema = Schema.protocol

let rec value (ty : Schema.ty) : Yojson.Safe.t Gen.t =
  let open Gen in
  let fields (fields : Schema.field list) =
    flatten_list (List.map (fun (field : Schema.field) -> map (fun json -> (field.name, json)) (value field.ty)) fields)
  in
  match ty with
  | String | Id _ -> map (fun text -> `String text) Pbt.utf8
  | Int -> map (fun number -> `Int number) (oneof [ int_small; int ])
  | Float -> map (fun number -> `Float number) (oneof [ float_range (-1e9) 1e9; oneof_list [ 0.; -0.; 0.1; 1e300; 5e-324 ] ])
  | Option inner -> map (Option.value ~default:`Null) (option (value inner))
  | List inner -> map (fun items -> `List items) (list_size (int_range 0 4) (value inner))
  | Json -> Pbt.json
  | Record name ->
      let record = List.find (fun (record : Schema.record) -> record.name = name) schema.records in
      map (fun members -> `Assoc members) (fields record.fields)
  | Variant name ->
      let variant = List.find (fun (variant : Schema.variant) -> variant.name = name) schema.variants in
      oneof_list variant.cases
      >>= fun case ->
      let tag = ("tag", `String case.tag) in
      (match case.carries with
       | Bare -> pure [ tag ]
       | Value carried -> map (fun json -> [ tag; ("value", json) ]) (value carried)
       | Fields (first, rest) -> map (List.cons tag) (fields (first :: rest)))
      |> map (fun members -> `Assoc members)

let message (messages : Schema.message list) =
  let open Gen in
  oneof_list messages
  >>= fun message ->
  map
    (fun payload -> (message.kind, `Assoc payload))
    (flatten_list
       (List.map (fun (field : Schema.field) -> map (fun json -> (field.name, json)) (value field.ty)) message.fields))

let print (kind, payload) = kind ^ " " ^ Yojson.Safe.to_string payload

let textually json = Yojson.Safe.from_string (Yojson.Safe.to_string json)

let shuffled = function
  | `Assoc members -> `Assoc (List.rev members)
  | json -> json

let fault_text (`Protocol fault) =
  match (fault : Protocol.fault) with
  | Unknown_kind { kind } -> "unknown kind " ^ kind
  | Mismatch { expected; got } -> "expected " ^ expected ^ ", got " ^ got
  | Unknown_tag { variant; given } -> "unknown tag " ^ given ^ " of " ^ variant

let decoded name decode encode =
  Result.fold ~error:(fun fault -> Test.fail_reportf "%s: %s" name (fault_text fault)) ~ok:(fun value -> encode value) decode

let event (kind, payload) =
  `Assoc [ ("seq", `Int 7); ("ts", `Float 1763540000.25); ("session", `String "s"); ("kind", `String kind); ("payload", payload) ]

let command (kind, payload) = `Assoc [ ("kind", `String kind); ("payload", payload) ]

let () =
  let count = Pbt.count 500 in
  Pbt.run
    [
      Test.make ~name:"every event decodes and encodes back to the same JSON" ~count ~print (message schema.events)
        (fun message ->
          let json = event message in
          List.for_all
            (fun json -> decoded "event" (Protocol.event_of_json json) (fun event -> Yojson.Safe.equal (Protocol.event_to_json event) json))
            [ json; textually json ]);
      Test.make ~name:"every command decodes and encodes back to the same JSON" ~count ~print (message schema.commands)
        (fun message ->
          let json = command message in
          List.for_all
            (fun json ->
              decoded "command" (Protocol.command_of_json json) (fun command ->
                  Yojson.Safe.equal (Protocol.command_to_json command) json))
            [ json; textually json ]);
      Test.make ~name:"every reply, problems and infos included, decodes and encodes back" ~count ~print (message schema.replies)
        (fun message ->
          let json = command message in
          decoded "reply" (Protocol.reply_of_json json) (fun reply ->
              Yojson.Safe.equal (Protocol.inbound_to_json (Replied reply)) (`Assoc [ ("reply", json) ])));
      Test.make ~name:"the order of payload fields does not matter" ~count ~print (message schema.events) (fun (kind, payload) ->
          decoded "event" (Protocol.event_of_json (event (kind, shuffled payload))) (fun event' ->
              Yojson.Safe.equal (Protocol.event_to_json event') (event (kind, payload))));
      Test.make ~name:"an unknown kind is refused as unknown_kind" ~count ~print:Fun.id Pbt.utf8 (fun kind ->
          List.exists (fun (message : Schema.message) -> message.kind = kind) schema.events
          ||
          match Protocol.event_of_json (event (kind, `Assoc [])) with
          | Error (`Protocol (Unknown_kind { kind = refused })) -> refused = kind
          | Ok _ | Error (`Protocol (Mismatch _ | Unknown_tag _)) -> false);
      Test.make ~name:"a payload field of the wrong type is refused, never accepted" ~count ~print (message schema.events)
        (fun (kind, payload) ->
          match payload with
          | `Assoc ((name, `String _) :: rest) ->
              Result.is_error (Protocol.event_of_json (event (kind, `Assoc ((name, `List [ `Bool true ]) :: rest)))) |> fun refused ->
              refused || Test.fail_reportf "%s accepted a list for %s" kind name
          | _ -> true);
      Test.make ~name:"any JSON a widget draws, NaN and infinities included, prints as standard JSON" ~count
        ~print:Yojson.Safe.to_string Pbt.json (fun tree ->
          let rec poisoned (json : Yojson.Safe.t) : Yojson.Safe.t =
            match json with
            | `Float number -> `Float (if number < 0. then Float.nan else Float.infinity)
            | `List items -> `List (List.map poisoned items)
            | `Assoc members -> `Assoc (List.map (fun (key, value) -> (key, poisoned value)) members)
            | scalar -> scalar
          in
          let body = Protocol.Widget_tree { widget = Widget_id "w"; tree = `List [ poisoned tree; `Float Float.nan ] } in
          match Yojson.Safe.to_string ~std:true (Protocol.event_to_json { seq = 1; ts = 0.; session = Session_id "s"; body }) with
          | _ -> true
          | exception Yojson.Json_error report -> Test.fail_reportf "%s" report);
    ]
