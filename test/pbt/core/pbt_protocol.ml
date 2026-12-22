open QCheck2

let print (kind, payload) = kind ^ " " ^ Yojson.Safe.to_string payload

let textually json = Yojson.Safe.from_string (Yojson.Safe.to_string json)

let shuffled = function
  | `Assoc members -> `Assoc (List.rev members)
  | json -> json

let fault_text (`Protocol fault) =
  match (fault : Protocol.fault) with
  | Unknown_kind { kind } -> "unknown kind " ^ kind
  | Misshapen { report } -> report

let decoded name decode encode =
  Result.fold ~error:(fun fault -> Test.fail_reportf "%s: %s" name (fault_text fault)) ~ok:(fun value -> encode value) decode

let event (kind, payload) =
  `Assoc [ ("seq", `Int 7); ("ts", `Float 1763540000.25); ("session", `String "s"); ("kind", `String kind); ("payload", payload) ]

let command (kind, payload) = `Assoc [ ("kind", `String kind); ("payload", payload) ]

let () =
  let count = Pbt.count 500 in
  Pbt.run
    [
      Test.make ~name:"every event decodes and encodes back to the same JSON" ~count ~print (Arbitrary.message Schema.protocol.events)
        (fun message ->
          let json = event message in
          List.for_all
            (fun json -> decoded "event" (Protocol.event_parsed json) (fun event -> Yojson.Safe.equal (Protocol.event_to_json event) json))
            [ json; textually json ]);
      Test.make ~name:"every command decodes and encodes back to the same JSON" ~count ~print (Arbitrary.message (List.map Schema.message_of_command Schema.protocol.commands))
        (fun message ->
          let json = command message in
          List.for_all
            (fun json ->
              decoded "command" (Protocol.command_parsed json) (fun command ->
                  Yojson.Safe.equal (Protocol.command_to_json command) json))
            [ json; textually json ]);
      Test.make ~name:"every reply, problems and infos included, decodes and encodes back" ~count ~print (Arbitrary.message Schema.protocol.replies)
        (fun message ->
          let json = command message in
          decoded "reply" (Protocol.reply_parsed json) (fun reply ->
              Yojson.Safe.equal (Protocol.inbound_to_json (Replied reply)) (`Assoc [ ("reply", json) ])));
      Test.make ~name:"every kind of command, each in one run, reads as that kind and back as the same value from its printed JSON"
        ~count:(Pbt.count 100) ~print:(fun messages -> String.concat "\n" (List.map print messages))
        (Arbitrary.every ~ids:(fun _ -> Pbt.utf8) (List.map Schema.message_of_command Schema.protocol.commands))
        (List.for_all (fun (kind, payload) ->
             decoded kind (Protocol.command_of_kind ~kind payload) (fun command ->
                 String.equal (Protocol.command_kind command) kind
                 && Protocol.command_parsed (textually (Protocol.command_to_json command)) = Ok command
                 && Yojson.Safe.equal (Protocol.command_payload command) payload)));
      Test.make ~name:"every kind of reply, each in one run, reads back as the same value from its printed JSON"
        ~count:(Pbt.count 100) ~print:(fun messages -> String.concat "\n" (List.map print messages))
        (Arbitrary.every ~ids:(fun _ -> Pbt.utf8) Schema.protocol.replies)
        (List.for_all (fun message ->
             decoded (fst message) (Protocol.reply_parsed (command message)) (fun reply ->
                 Protocol.reply_parsed (textually (Protocol.reply_to_json reply)) = Ok reply
                 && Yojson.Safe.equal (Protocol.reply_payload reply) (snd message))));
      Test.make ~name:"every kind of event, each in one run, reads as that kind and back as the same value from its printed JSON"
        ~count:(Pbt.count 100) ~print:(fun messages -> String.concat "\n" (List.map print messages))
        (Arbitrary.every ~ids:(fun _ -> Pbt.utf8) Schema.protocol.events)
        (List.for_all (fun message ->
             decoded (fst message) (Protocol.event_parsed (event message)) (fun parsed ->
                 String.equal (Protocol.event_kind parsed) (fst message)
                 && Protocol.event_parsed (textually (Protocol.event_to_json parsed)) = Ok parsed)));
      Test.make ~name:"an event and any named type written before 2026-12-14 read as today's, byte for byte, and today's stay as they are" ~count
        ~print:(fun ((event, _), (_, value)) -> print event ^ " " ^ Yojson.Safe.to_string value)
        Gen.(
          pair
            (oneof_list Schema.protocol.events >>= fun (message : Schema.message) -> map (fun event -> (event, message.fields)) (Arbitrary.message [ message ]))
            (oneof_list
               (List.map (fun (record : Schema.record) : Schema.ty -> Record record.name) Schema.protocol.records
               @ List.map (fun (variant : Schema.variant) : Schema.ty -> Variant variant.name) Schema.protocol.variants)
            >>= fun ty -> map (fun value -> (ty, value)) (Arbitrary.value ty)))
        (fun (((kind, payload), fields), (ty, value)) ->
          let today = event (kind, payload) in
          let before =
            event (kind, `Assoc (List.map (fun (field : Schema.field) -> (field.name, Arbitrary.tagged field.ty (Yojson.Safe.Util.member field.name payload))) fields))
          in
          let same one other = String.equal (Yojson.Safe.to_string one) (Yojson.Safe.to_string other) in
          same (Older.event before) today
          && same (Older.event today) today
          && same (Older.value ty (Arbitrary.tagged ty value)) value
          && same (Older.value ty value) value
          && same (Older.before ty value) (Arbitrary.tagged ty value));
      Test.make ~name:"the order of payload fields does not matter" ~count ~print (Arbitrary.message Schema.protocol.events) (fun (kind, payload) ->
          decoded "event" (Protocol.event_parsed (event (kind, shuffled payload))) (fun event' ->
              Yojson.Safe.equal (Protocol.event_to_json event') (event (kind, payload))));
      Test.make ~name:"an unknown kind is refused as unknown_kind" ~count ~print:Fun.id Pbt.utf8 (fun kind ->
          List.exists (fun (message : Schema.message) -> message.kind = kind) Schema.protocol.events
          ||
          match Protocol.event_parsed (event (kind, `Assoc [])) with
          | Error (`Protocol (Unknown_kind { kind = refused })) -> refused = kind
          | Ok _ | Error (`Protocol (Misshapen _)) -> false);
      Test.make ~name:"a payload field of the wrong type is refused, never accepted" ~count ~print (Arbitrary.message Schema.protocol.events)
        (fun (kind, payload) ->
          match payload with
          | `Assoc ((name, `String _) :: rest) ->
              Result.is_error (Protocol.event_parsed (event (kind, `Assoc ((name, `List [ `Bool true ]) :: rest)))) |> fun refused ->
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
          let frame =
            Protocol.Display_frame
              { surface = Widget_id "w"; version = 1; base = 0; edits = `List [ `Assoc [ ("path", `List []); ("set", `List [ poisoned tree; `Float Float.nan ]) ] ] }
          in
          match Yojson.Safe.to_string ~std:true (Protocol.inbound_to_json (Replied frame)) with
          | _ -> true
          | exception Yojson.Json_error report -> Test.fail_reportf "%s" report);
    ]
