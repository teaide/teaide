open QCheck2

let rec drawn ~ids (ty : Schema.ty) : Yojson.Safe.t Gen.t =
  let open Gen in
  let fields (fields : Schema.field list) =
    flatten_list (List.map (fun (field : Schema.field) -> map (fun json -> (field.name, json)) (drawn ~ids field.ty)) fields)
  in
  match ty with
  | String -> map (fun text -> `String text) Pbt.utf8
  | Id kind -> map (fun text -> `String text) (ids kind)
  | Int -> map (fun number -> `Int number) (oneof [ int_small; int ])
  | Float -> map (fun number -> `Float number) (oneof [ float_range (-1e9) 1e9; oneof_list [ 0.; -0.; 0.1; 1e300; 5e-324 ] ])
  | Option inner -> map (Option.value ~default:`Null) (option (drawn ~ids inner))
  | List inner -> map (fun items -> `List items) (list_size (int_range 0 4) (drawn ~ids inner))
  | Json -> Pbt.json
  | Record name ->
      let record = List.find (fun (record : Schema.record) -> record.name = name) Schema.protocol.records in
      map (fun members -> `Assoc members) (fields record.fields)
  | Variant name ->
      let variant = List.find (fun (variant : Schema.variant) -> variant.name = name) Schema.protocol.variants in
      oneof_list variant.cases
      >>= fun case ->
      let carrying payload = `List [ `String case.tag; payload ] in
      (match case.carries with
       | Bare -> pure (`String case.tag)
       | Value carried -> map carrying (drawn ~ids carried)
       | Fields (first, rest) -> map (fun members -> carrying (`Assoc members)) (fields (first :: rest)))

let value ty = drawn ~ids:(fun _ -> Pbt.utf8) ty

let payload ~ids (message : Schema.message) =
  Gen.map
    (fun members -> `Assoc members)
    (Gen.flatten_list (List.map (fun (field : Schema.field) -> Gen.map (fun json -> (field.name, json)) (drawn ~ids field.ty)) message.fields))

let message (messages : Schema.message list) =
  Gen.(oneof_list messages >>= fun message -> map (fun payload -> (message.kind, payload)) (payload ~ids:(fun _ -> Pbt.utf8) message))

let every ~ids (messages : Schema.message list) =
  Gen.flatten_list (List.map (fun (message : Schema.message) -> Gen.map (fun payload -> (message.kind, payload)) (payload ~ids message)) messages)

let rec tagged (ty : Schema.ty) (json : Yojson.Safe.t) : Yojson.Safe.t =
  let members (fields : Schema.field list) json =
    List.map (fun (field : Schema.field) -> (field.name, tagged field.ty (Yojson.Safe.Util.member field.name json))) fields
  in
  match (ty, json) with
  | Option _, `Null | (String | Int | Float | Id _ | Json), _ -> json
  | Option inner, _ -> tagged inner json
  | List inner, _ -> `List (List.map (tagged inner) (Yojson.Safe.Util.to_list json))
  | Record name, _ ->
      `Assoc (members (List.find (fun (record : Schema.record) -> record.name = name) Schema.protocol.records).fields json)
  | Variant name, _ ->
      let tag, payload = match json with `List [ `String tag; payload ] -> (tag, payload) | _ -> (Yojson.Safe.Util.to_string json, `Null) in
      let variant = List.find (fun (variant : Schema.variant) -> variant.name = name) Schema.protocol.variants in
      `Assoc
        (("tag", `String tag)
        ::
        (match (List.find (fun (case : Schema.case) -> case.tag = tag) variant.cases).carries with
        | Bare -> []
        | Value carried -> [ ("value", tagged carried payload) ]
        | Fields (first, rest) -> members (first :: rest) payload))

let body =
  Gen.map
    (fun (kind, payload) ->
      match Protocol.event_parsed (`Assoc [ ("seq", `Int 1); ("ts", `Float 0.); ("session", `String "s"); ("kind", `String kind); ("payload", payload) ]) with
      | Ok event -> event.body
      | Error _ -> failwith ("an undecodable " ^ kind))
    (message Schema.protocol.events)
