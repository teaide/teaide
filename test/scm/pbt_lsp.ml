open QCheck2

let member key json = match json with `Assoc fields -> Option.value ~default:`Null (List.assoc_opt key fields) | _ -> `Null
let present json = match json with `Null -> None | given -> Some given
let text json = match json with `String text -> text | _ -> ""
let number json = match json with `Int number -> Some number | _ -> None
let word = Gen.oneof_list [ ""; "x"; "file:///a.ml"; "é😀"; "a\nb"; "int -> int" ]
let small = Gen.int_range 0 40
let position = Gen.map2 (fun line character -> `Assoc [ ("line", `Int line); ("character", `Int character) ]) small small
let range = Gen.map2 (fun start finish -> `Assoc [ ("start", start); ("end", finish) ]) position position

let some_of keys =
  Gen.map (fun fields -> `Assoc (List.filter_map Fun.id fields)) (Gen.flatten_list (List.map (fun (key, value) -> Gen.option (Gen.map (fun value -> (key, value)) value)) keys))

let location =
  Gen.oneof
    [
      some_of [ ("uri", Gen.map (fun uri -> `String uri) word); ("range", range) ];
      some_of
        [
          ("targetUri", Gen.map (fun uri -> `String uri) word);
          ("targetRange", range);
          ("targetSelectionRange", range);
          ("originSelectionRange", range);
        ];
    ]

let shaped one = Gen.oneof [ Gen.pure `Null; one; Gen.map (fun items -> `List items) (Gen.list_size (Gen.int_range 0 5) one) ]
let coordinates json = (Option.value ~default:0 (number (member "line" json)), Option.value ~default:0 (number (member "character" json)))
let printed json = Yojson.Basic.pretty_to_string json

let locations_read =
  Test.make ~name:"a Location, a list of Locations or of LocationLinks is read as the hand reader read it" ~count:(Pbt.count 500) ~print:printed
    (shaped location) (fun reply ->
      let before =
        List.map
          (fun link ->
            let uri = text (Option.value ~default:(member "uri" link) (present (member "targetUri" link))) in
            let range = Option.value ~default:(member "range" link) (present (member "targetSelectionRange" link)) in
            (uri, coordinates (member "start" range), Option.map (fun origin -> (coordinates (member "start" origin), coordinates (member "end" origin))) (present (member "originSelectionRange" link))))
          (match reply with `List links -> links | `Null -> [] | link -> [ link ])
      in
      let (Lsp_json.Many links) = Lsp_json.many_of_json Lsp_json.location_of_json reply in
      let at ({ line; character } : Lsp_json.position) = (line, character) in
      before
      = List.map
          (fun ({ uri; range; target_uri; target_selection_range; origin_selection_range } : Lsp_json.location) ->
            let range = Option.value ~default:Lsp_json.nowhere (match target_selection_range with Some _ -> target_selection_range | None -> range) in
            ( Option.value ~default:"" (match target_uri with Some _ -> target_uri | None -> uri),
              at range.start,
              Option.map (fun (origin : Lsp_json.range) -> (at origin.start, at origin.end_)) origin_selection_range ))
          links)

let markup =
  let marked = some_of [ ("value", Gen.map (fun value -> `String value) word); ("language", Gen.map (fun language -> `String language) word); ("kind", Gen.pure (`String "markdown")) ] in
  let one = Gen.oneof [ Gen.map (fun value -> `String value) word; marked; Gen.pure `Null; Gen.pure (`Int 3) ] in
  Gen.oneof [ one; Gen.map (fun parts -> `List parts) (Gen.list_size (Gen.int_range 0 4) one) ]

let markup_read =
  Test.make ~name:"a text, a MarkupContent, a MarkedString or a list of them is the markdown the hand reader made" ~count:(Pbt.count 500) ~print:printed
    markup (fun json ->
      let rec markdown = function
        | `String text -> text
        | `List parts -> String.concat "\n\n" (List.filter (fun part -> part <> "") (List.map markdown parts))
        | `Assoc _ as part -> (
            let value = text (member "value" part) in
            match member "language" part with `String language -> Printf.sprintf "```%s\n%s\n```" language value | _ -> value)
        | _ -> ""
      in
      let (Lsp_json.Markup read) = Lsp_json.markup_of_json json in
      read = markdown json)

let completion = some_of [ ("label", Gen.map (fun label -> `String label) word); ("sortText", Gen.map (fun sort -> `String sort) word); ("kind", Gen.map (fun kind -> `Int kind) small) ]

let completions =
  Gen.oneof
    [
      shaped completion;
      Gen.map2
        (fun incomplete items -> `Assoc [ ("isIncomplete", `Bool incomplete); ("items", `List items) ])
        Gen.bool (Gen.list_size (Gen.int_range 0 5) completion);
    ]

let completions_read =
  Test.make ~name:"completions as a list or a CompletionList keep their items and whether more there are" ~count:(Pbt.count 500) ~print:printed
    completions (fun reply ->
      let before_items = match reply with `List items -> items | found -> (match member "items" found with `List items -> items | _ -> []) in
      let (Lsp_json.Completed { incomplete; items }) = Lsp_json.completed_of_json reply in
      List.map (fun item -> text (member "label" item)) before_items = List.map (fun (item : Lsp_json.completion) -> Option.value ~default:"" item.label) items
      && (member "isIncomplete" reply = `Bool true) = (incomplete = Some Derived.Flag.On))

let sync =
  Gen.oneof
    [ Gen.map (fun kind -> `Int kind) (Gen.int_range 0 3); Gen.map (fun kind -> `Assoc [ ("openClose", `Bool true); ("change", `Int kind) ]) (Gen.int_range 0 3); Gen.pure `Null; Gen.pure (`Bool true) ]

let sync_read =
  Test.make ~name:"a server is sent the changed stretch only when it asks for incremental changes" ~count:(Pbt.count 200) ~print:printed sync (fun json ->
      let incremental = match json with `Int 2 -> true | `Assoc _ -> member "change" json = `Int 2 | _ -> false in
      incremental = (Lsp_json.sync_of_json json = Lsp_json.Incremental))

let () = Pbt.run [ locations_read; markup_read; completions_read; sync_read ]
