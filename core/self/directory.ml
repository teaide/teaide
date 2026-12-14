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

let served map (request : Scheme.request) : Scheme.response =
  let split path = List.filter (fun name -> name <> "" && name <> ".") (String.split_on_char '/' path) in
  let kinded kind =
    List.filter_map
      (fun (entry : Catalogue.entry) -> match entry.ref.kind = kind with true -> Some (split entry.ref.id, entry) | false -> None)
      (Catalogue.entries map)
  in
  let text entry = Yojson.Safe.pretty_to_string (Catalogue.json entry) ^ "\n" in
  let placed path =
    match split path with
    | [] -> `Top
    | word :: inside -> Option.fold ~none:`Nowhere ~some:(fun kind -> `Kind (kind, inside)) (Ref.kind_of_word word)
  in
  let entry path =
    match placed path with
    | `Top | `Nowhere -> None
    | `Kind (kind, inside) -> List.find_map (fun (names, entry) -> match names = inside with true -> Some entry | false -> None) (kinded kind)
  in
  match request with
  | List path -> (
      match placed path with
      | `Nowhere -> Missing path
      | `Top ->
          Listing
            (List.filter_map
               (fun kind -> match kinded kind with [] -> None | _ :: _ -> Some { Scheme.name = Ref.word kind; kind = Folder; size = 0 })
               Ref.kinds)
      | `Kind (kind, inside) -> (
          let depth = List.length inside in
          let children =
            List.filter_map
              (fun (names, entry) ->
                match (List.length names > depth, List.filteri (fun at _ -> at < depth) names = inside) with
                | true, true ->
                    Some
                      (match List.length names = depth + 1 with
                      | true -> { Scheme.name = List.nth names depth; kind = File; size = String.length (text entry) }
                      | false -> { Scheme.name = List.nth names depth; kind = Folder; size = 0 })
                | _, _ -> None)
              (kinded kind)
          in
          match children with
          | [] -> Missing path
          | _ :: _ -> Listing (List.sort_uniq (fun (one : Scheme.entry) (other : Scheme.entry) -> String.compare one.name other.name) children)))
  | Read path -> Option.fold ~none:(Scheme.Missing path) ~some:(fun entry -> let text = text entry in Scheme.Contents { text; version = Some (Digest.to_hex (Digest.string text)) }) (entry path)
  | Stat path -> Option.fold ~none:(Scheme.Missing path) ~some:(fun entry -> Scheme.Stated (Digest.to_hex (Digest.string (text entry)))) (entry path)
  | Search _ -> Unsupported
  | Write _ | Remove _ | Commit _ | Run _ -> Refused "the self map is read-only; ui.open opens a thing for the person"
