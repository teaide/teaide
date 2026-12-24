open Jsonkit.Primitives

type searched = {
  query : Derived.Words.t; [@description "The name or the text to find."]
  glob : string option;
      [@option]
      [@description "Only files matching this glob, such as src/**/*.ml or *.ts; a glob without a slash matches the file name in any folder."]
  limit : int option; [@option] [@description "The most hits to answer with: 40 unless set, at most 200."]
}
[@@deriving json, jsonschema]

type found = {
  name : Derived.Words.t; [@description "The name to find, as code calls it."]
  limit : int option; [@option] [@description "The most definitions to answer with: 20 unless set, at most 100."]
}
[@@deriving json, jsonschema]

type asked = { query : Search.query; glob : Assist.Glob.t option; limit : int }
type named = { name : string; most : int }
type malformed = { code : string; glob : string } [@@deriving to_json]
type symbol = { name : string; kind : string; file : string; line : int; detail : string; from : string; references : int } [@@deriving to_json, jsonschema]
type symbols = { symbols : symbol list; more : int } [@@deriving to_json, jsonschema]


let searching = { Derived.schema = searched_jsonschema; of_json = searched_of_json }
let finding = { Derived.schema = found_jsonschema; of_json = found_of_json }

let sought ({ query; glob; limit } : searched) =
  let query = Search.query query and limit = max 1 (min 200 (Option.value ~default:40 limit)) in
  Option.fold
    ~none:(Ok { query; glob = None; limit })
    ~some:(fun pattern ->
      Result.fold
        ~ok:(fun glob -> Ok { query; glob = Some glob; limit })
        ~error:(fun (`Glob _) -> Error (malformed_to_json { code = "malformed_glob"; glob = pattern } :> Yojson.Safe.t))
        (Assist.Glob.parse pattern))
    (Option.bind glob (function "" -> None | pattern -> Some pattern))

let wanted ({ name; limit } : found) = { name = Derived.Words.said name; most = max 1 (min 100 (Option.value ~default:20 limit)) }
let asked arguments = Result.bind (Integration.Refusal.given "search" searching arguments) sought
let named arguments = Result.map wanted (Integration.Refusal.given "symbol" finding arguments)

let search serve =
  Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Project) ~name:"search"
    ~about:
      "Finds a name or text in the project's files, as git sees them (never in ignored files), with the changes you \
       staged. A name (letters, digits, _ . ' $) matches as a whole word: each hit says whether its line is the name's \
       top-level definition or a use. Other text matches anywhere, with its case only when it has a capital. Answers \
       JSON: {hits: [{file, line, snippet, kind: definition | use | text}], more}, definitions first, then the files \
       whose symbols have most to do with the query, at most 20 lines a file."
    ~answer:Search.t_jsonschema Reads searching
    (fun searched ~given:_ ->
      Result.fold ~error:Lwt.return_error
        ~ok:(fun asked -> Lwt.map (fun found -> Ok (Search.to_json found :> Yojson.Safe.t)) (serve asked))
        (sought searched))

let symbol serve =
  Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Project) ~name:"symbol"
    ~about:
      "Where a name is defined, from the project's index, without reading files: each definition's kind, file and line, \
       the type or signature the language server or the file's outline gives, where that came from (the server's \
       name, or lexical), and how often the project uses the name. A dotted name (Index.built) puts the module's file \
       first. Answers JSON: {symbols: [{name, kind, file, line, detail, from, references}], more}."
    ~answer:symbols_jsonschema Reads finding
    (fun found ~given:_ -> Lwt.map Result.ok (serve (wanted found)))

let defined engine ~root found { name; most } =
  let shown = List.filteri (fun at _ -> at < most) found in
  let count = Uses.counted engine ~root (List.map (fun (definition : Index.definition) -> definition.name) shown) in
  let called = Option.fold ~none:name ~some:(fun dot -> String.sub name (dot + 1) (String.length name - dot - 1)) (String.rindex_opt name '.') in
  (symbols_to_json
     {
       symbols =
         List.map
           (fun ({ name; kind; path; line; detail; source } : Index.definition) ->
             { name = called; kind; file = path; line; detail; from = (match source with Lexical -> "lexical" | Server server -> server); references = max 0 (count name - 1) })
           shown;
       more = max 0 (List.length found - most);
     }
    :> Yojson.Safe.t)
