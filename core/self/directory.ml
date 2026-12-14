open Jsonkit.Primitives

module Kind = Derived.One_of (struct
  type t = Ref.kind

  let all = Ref.kinds
  let to_string kind = Ref.word kind
end)

type listing = {
  kind : Kind.t option;
      [@option]
      [@description
        "Only this kind: view, widget, layout, layer, pack, goal, agent, person, file, diff, comment, integration, setting, command, evidence, machine, terminal, thread or budget."]
}
[@@deriving json, jsonschema]

type resolving = {
  words : Derived.Words.t;
      [@description "The words, as a person would say them: \"the review room\", \"Mira's comment\", \"терминал с тестами\"."]
}
[@@deriving json, jsonschema]

type naming = { ref : Derived.Words.t [@description "A ref of the self map, such as teaide:file/README.md or teaide:widget/SentryIssues."] }
[@@deriving json, jsonschema]

type audience = For_person [@name "person"] | For_everyone [@name "everyone"] [@@deriving json, jsonschema] [@@compact_variants]

type opening = {
  ref : Derived.Words.t; [@description "A ref of the self map, such as teaide:file/README.md or teaide:widget/SentryIssues."]
  audience : audience option; [@option] [@key "for"] [@description "person (the default) or everyone."]
}
[@@deriving json, jsonschema]

type read = List of listing | Resolve of resolving | Entry of naming
type call = Read of read | Open of opening

(** Why a call did nothing, with the ref that names nothing. *)
type refusal = { code : string; ref : Derived.Words.t } [@@deriving to_json]

(** Why [open] does nothing for a caller that is no agent. *)
type agents_only = { code : string; detail : string } [@@deriving to_json]

type listed = { entries : Derived.Foreign.t list } [@@deriving to_json]
type found = { found : Derived.Foreign.t } [@@deriving to_json]
type between = { between : Derived.Foreign.t list } [@@deriving to_json]
type unknown = { unknown : Derived.Words.t } [@@deriving to_json]

let offers : call Integration.Offer.t list =
  [
    Offer
      {
        name = "list";
        about =
          "The things TeaIDE can name that you may see, of one kind or all: each with its ref, kind, title, names, what it shows now (about), \
           what can be done to it (acts, the messages its program accepts, the commands that take it) and where it is (open or closed, and who has it open).";
        access = Reads;
        arguments = { schema = listing_jsonschema; of_json = listing_of_json };
        call = (fun asked -> Read (List asked));
      };
    Offer
      {
        name = "resolve";
        about = "What words name in the self map, with no model: {found: entry}, {between: [two to four entries]} or {unknown}.";
        access = Reads;
        arguments = { schema = resolving_jsonschema; of_json = resolving_of_json };
        call = (fun asked -> Read (Resolve asked));
      };
    Offer
      {
        name = "entry";
        about = "One thing of the self map by its ref, as list gives it.";
        access = Reads;
        arguments = { schema = naming_jsonschema; of_json = naming_of_json };
        call = (fun asked -> Read (Entry asked));
      };
    Offer
      {
        name = "open";
        about =
          "Opens a thing of the self map for the person (or for everyone), after the person allows it: a file in the editor, a view in its dock, a session's chat, a thread. Never silent.";
        access = Changes;
        arguments = { schema = opening_jsonschema; of_json = opening_of_json };
        call = (fun asked -> Open asked);
      };
  ]

let found map ref =
  let refused code = (refusal_to_json { code; ref } :> Yojson.Safe.t) in
  Result.bind
    (Result.map_error (fun (`Ref _) -> refused "not_a_ref") (Ref.of_uri (ref : Derived.Words.t :> string)))
    (fun named -> Option.to_result ~none:(refused "not_found") (Catalogue.find map named))

let answered map read =
  let entry found = Derived.Foreign.Foreign (Yojson.Safe.to_basic (Catalogue.json found)) in
  let ok json = Ok (json : Yojson.Basic.t :> Yojson.Safe.t) in
  match read with
  | List { kind } ->
      let wanted (entry : Catalogue.entry) = Option.fold ~none:true ~some:(fun (Kind.One kind) -> entry.ref.kind = kind) kind in
      ok (listed_to_json { entries = List.map entry (List.filter wanted (Catalogue.entries map)) })
  | Resolve { words } ->
      ok
        (match Summoning.resolve map ~within:None Show (words :> string) with
        | Found named -> found_to_json { found = entry named }
        | Between (first, second, rest) -> between_to_json { between = List.map entry (first :: second :: rest) }
        | Unknown -> unknown_to_json { unknown = words })
  | Entry { ref } -> Result.map Catalogue.json (found map ref)

let opened map ({ ref; audience } : opening) =
  Result.map
    (fun entry -> (entry, match audience with Some For_everyone -> Summoning.Everyone | Some For_person | None -> Speaker))
    (found map ref)

let hosted map = function
  | Read read -> answered map read
  | Open _ ->
      Error
        (agents_only_to_json
           { code = "agents_only"; detail = "ui.open opens for the person from an agent's call, through the consent card; the person opens by words" }
          :> Yojson.Safe.t)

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
