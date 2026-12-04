type read = List | Resolve | Entry

let read_of_tool = function "list" -> Some List | "resolve" -> Some Resolve | "entry" -> Some Entry | _ -> None
let failed code fields = `Assoc (("code", `String code) :: fields)
let text key arguments = match arguments with `Assoc fields -> (match List.assoc_opt key fields with Some (`String text) when text <> "" -> Some text | _ -> None) | _ -> None

let found map arguments =
  Option.fold ~none:(Error (failed "missing_argument" [ ("argument", `String "ref") ]))
    ~some:(fun uri ->
      Result.bind
        (Result.map_error (fun (`Ref _) -> failed "not_a_ref" [ ("ref", `String uri) ]) (Ref.of_uri uri))
        (fun ref -> Option.to_result ~none:(failed "not_found" [ ("ref", `String uri) ]) (Catalogue.find map ref)))
    (text "ref" arguments)

let answered map read arguments =
  let listed entries = `List (List.map Catalogue.json entries) in
  match read with
  | List ->
      Option.fold
        ~none:(Ok (`Assoc [ ("entries", listed (Catalogue.entries map)) ]))
        ~some:(fun word ->
          Option.fold ~none:(Error (failed "not_a_kind" [ ("kind", `String word) ]))
            ~some:(fun kind -> Ok (`Assoc [ ("entries", listed (List.filter (fun (entry : Catalogue.entry) -> entry.ref.kind = kind) (Catalogue.entries map))) ]))
            (Ref.kind_of_word word))
        (text "kind" arguments)
  | Resolve ->
      Option.fold ~none:(Error (failed "missing_argument" [ ("argument", `String "words") ]))
        ~some:(fun words ->
          Ok
            (match Summoning.resolve map ~within:None Show words with
            | Found entry -> `Assoc [ ("found", Catalogue.json entry) ]
            | Between (first, second, rest) -> `Assoc [ ("between", listed (first :: second :: rest)) ]
            | Unknown -> `Assoc [ ("unknown", `String words) ]))
        (text "words" arguments)
  | Entry -> Result.map Catalogue.json (found map arguments)

let opened map arguments =
  Result.bind (found map arguments) (fun entry ->
      match text "for" arguments with
      | None | Some "person" -> Ok (entry, Summoning.Speaker)
      | Some "everyone" -> Ok (entry, Everyone)
      | Some other -> Error (failed "not_an_audience" [ ("for", `String other) ]))
