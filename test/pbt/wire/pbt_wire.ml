open QCheck2

let rec distinct (json : Yojson.Safe.t) : Yojson.Safe.t =
  match json with
  | `List items -> `List (List.map distinct items)
  | `Assoc members ->
      `Assoc
        (List.rev
           (List.fold_left
              (fun kept (key, value) -> if List.mem_assoc key kept then kept else (key, distinct value) :: kept)
              [] members))
  | scalar -> scalar

let tree = Gen.map distinct Pbt.json

let rec mutant (json : Yojson.Safe.t) : Yojson.Safe.t Gen.t =
  let open Gen in
  let kept item = oneof_weighted [ (4, pure [ item ]); (1, pure []); (1, map (fun fresh -> [ fresh; item ]) tree) ] in
  oneof_weighted
    [
      (3,
        match json with
        | `List items ->
            map (fun items -> `List (List.concat items)) (flatten_list (List.map (fun item -> mutant item >>= kept) items))
        | `Assoc members ->
            map
              (fun members -> distinct (`Assoc (List.concat members)))
              (flatten_list
                 (List.map
                    (fun (key, value) ->
                      mutant value >>= fun value ->
                      oneof_weighted [ (5, pure [ (key, value) ]); (1, pure []); (1, map (fun key -> [ (key, value) ]) Pbt.key) ])
                    members))
        | scalar -> pure scalar);
      (1, tree);
    ]

let pair = Gen.(tree >>= fun old -> map (fun new_ -> (old, new_)) (oneof [ mutant old; tree ]))

let rec applied (json : Yojson.Safe.t) path change : Yojson.Safe.t =
  match (path, json) with
  | [], _ -> change json
  | Wire.Index index :: rest, `List items -> `List (List.mapi (fun at item -> if at = index then applied item rest change else item) items)
  | Wire.Key key :: rest, `Assoc members ->
      `Assoc (List.map (fun (label, value) -> if label = key then (label, applied value rest change) else (label, value)) members)
  | (Wire.Index _ | Wire.Key _) :: _, _ -> Test.fail_reportf "a path that does not exist in %s" (Yojson.Safe.to_string json)

let patched tree edits =
  List.fold_left
    (fun tree (edit : Wire.edit) ->
      match edit with
      | Set { path; value } -> applied tree path (fun _ -> value)
      | Splice { path; at; removed; inserted } ->
          applied tree path (function
            | `List items ->
                `List (List.filteri (fun index _ -> index < at) items @ inserted @ List.filteri (fun index _ -> index >= at + removed) items)
            | json -> Test.fail_reportf "a splice of %s" (Yojson.Safe.to_string json)))
    tree edits

let print (old, new_) = Yojson.Safe.to_string old ^ "\n  ->  " ^ Yojson.Safe.to_string new_

let () =
  let count = Pbt.count 1000 in
  Pbt.run
    [
      Test.make ~name:"applying diff a b to a gives b" ~count ~print pair (fun (old, new_) ->
          let edits = Wire.diff old new_ in
          Yojson.Safe.equal (patched old edits) new_
          || Test.fail_reportf "edits %s" (Yojson.Safe.to_string (`List (List.map Wire.edit_json edits))));
      Test.make ~name:"a tree diffed with itself has no edits" ~count ~print:Yojson.Safe.to_string Pbt.json (fun tree ->
          Wire.diff tree tree = []);
      Test.make ~name:"the edits of a diff survive their JSON text" ~count ~print pair (fun (old, new_) ->
          let text = Yojson.Safe.to_string (`List (List.map Wire.edit_json (Wire.diff old new_))) in
          Yojson.Safe.equal (Yojson.Safe.from_string text) (`List (List.map Wire.edit_json (Wire.diff old new_))));
      Test.make ~name:"a drawn number reaches the browser as standard JSON" ~count
        ~print:(fun number -> Printf.sprintf "%h" number)
        Gen.(oneof [ float; oneof_list [ Float.nan; Float.infinity; Float.neg_infinity; 1e15; -0. ] ])
        (fun number ->
          let tree = Wire.json (V_record [ ("ratio", V_number number) ]) in
          let frame = Protocol.Display_frame { surface = Widget_id "w"; version = 1; base = 0; edits = `List [ `Assoc [ ("path", `List []); ("set", tree) ] ] } in
          match Yojson.Safe.to_string ~std:true (Protocol.inbound_to_json (Replied frame)) with
          | _ -> true
          | exception Yojson.Json_error report -> Test.fail_reportf "%s" report);
    ]
