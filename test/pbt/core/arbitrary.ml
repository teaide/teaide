open QCheck2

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
      let record = List.find (fun (record : Schema.record) -> record.name = name) Schema.protocol.records in
      map (fun members -> `Assoc members) (fields record.fields)
  | Variant name ->
      let variant = List.find (fun (variant : Schema.variant) -> variant.name = name) Schema.protocol.variants in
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

let body =
  Gen.map
    (fun (kind, payload) ->
      match Protocol.event_of_json (`Assoc [ ("seq", `Int 1); ("ts", `Float 0.); ("session", `String "s"); ("kind", `String kind); ("payload", payload) ]) with
      | Ok event -> event.body
      | Error _ -> failwith ("an undecodable " ^ kind))
    (message Schema.protocol.events)
