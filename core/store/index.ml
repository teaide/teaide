module Category = struct
  type t = Developer_tools | Browser | Docs | Productivity | Games | Utilities

  let all = [ Developer_tools; Browser; Docs; Productivity; Games; Utilities ]

  let to_string = function
    | Developer_tools -> "developer-tools"
    | Browser -> "browser"
    | Docs -> "docs"
    | Productivity -> "productivity"
    | Games -> "games"
    | Utilities -> "utilities"

  let of_string text = List.find_opt (fun category -> to_string category = text) all
end

type release = { version : Apps.App.Version.t; hash : Package.Hash.t; file : string; size : int }

type entry = {
  name : Apps.App.Name.t;
  title : string;
  summary : string;
  author : string;
  key : Key.Public.t;
  kinds : Apps.App.Kind.t * Apps.App.Kind.t list;
  category : Category.t;
  rights : string list;
  tags : string list;
  licence : string;
  icon : string option;
  screenshots : string list;
  releases : release * release list;
  chain : string;
}

type t = { store : string; key : Key.Public.t; entries : entry list; head : string; signature : Key.Signature.t }
type listing = { summary : string; category : Category.t; tags : string list; licence : string; icon : string option; screenshots : string list }

type error =
  | Not_json of string
  | Misshaped of string
  | Not_canonical
  | Chain_broken of string
  | Another_key
  | Forged
  | Unlisted of string
  | Not_newer of { listed : string; given : string }

let schema = "teaide.store/1"
let digest text = Digestif.SHA256.(to_hex (digest_string text))
let strings items = `List (List.map (fun item -> `String item) items)

let release_json (release : release) =
  `Assoc
    [
      ("version", `String (Apps.App.Version.to_string release.version));
      ("hash", `String (Package.Hash.to_string release.hash));
      ("file", `String release.file);
      ("size", `Int release.size);
    ]

let core_json (entry : entry) =
  [
    ("name", `String (Apps.App.Name.to_string entry.name));
    ("title", `String entry.title);
    ("summary", `String entry.summary);
    ("author", `String entry.author);
    ("key", `String (Key.Public.to_string entry.key));
    ("kinds", strings (List.map Apps.App.Kind.to_string (fst entry.kinds :: snd entry.kinds)));
    ("category", `String (Category.to_string entry.category));
    ("rights", strings entry.rights);
    ("tags", strings entry.tags);
    ("licence", `String entry.licence);
    ("icon", Option.fold ~none:`Null ~some:(fun icon -> `String icon) entry.icon);
    ("screenshots", strings entry.screenshots);
  ]

let chained (entry : entry) =
  List.fold_left
    (fun previous release -> digest (previous ^ "\n" ^ digest (Yojson.Safe.to_string (release_json release))))
    (digest ("teaide-store/1 entry\n" ^ Yojson.Safe.to_string (`Assoc (core_json entry))))
    (List.rev (fst entry.releases :: snd entry.releases))

let header ~store ~key = Yojson.Safe.to_string (`Assoc [ ("schema", `String schema); ("store", `String store); ("key", `String (Key.Public.to_string key)) ])
let headed ~store ~key entries = List.fold_left (fun previous (entry : entry) -> digest (previous ^ "\n" ^ entry.chain)) (digest ("teaide-store/1 index\n" ^ header ~store ~key)) entries
let signed_text head = "teaide-store/1\n" ^ head

let print t =
  Yojson.Safe.to_string
    (`Assoc
       [
         ("schema", `String schema);
         ("store", `String t.store);
         ("key", `String (Key.Public.to_string t.key));
         ( "entries",
           `List
             (List.map
                (fun (entry : entry) ->
                  `Assoc (core_json entry @ [ ("releases", `List (List.map release_json (fst entry.releases :: snd entry.releases))); ("chain", `String entry.chain) ]))
                t.entries) );
         ("chain", `Assoc [ ("algorithm", `String "sha256"); ("head", `String t.head) ]);
         ("signature", `String (Key.Signature.to_string t.signature));
       ])
  ^ "\n"

let read ~trusted text =
  let ( let* ) = Result.bind in
  let misshaped field = Error (`Index (Misshaped field)) in
  let field name fields = Option.to_result ~none:(`Index (Misshaped name)) (List.assoc_opt name fields) in
  let text_of name fields = Result.bind (field name fields) (function `String text -> Ok text | _ -> misshaped name) in
  let texts name fields =
    Result.bind (field name fields) (function
      | `List items -> List.fold_right (fun item rest -> Result.bind rest (fun rest -> match item with `String text -> Ok (text :: rest) | _ -> misshaped name)) items (Ok [])
      | _ -> misshaped name)
  in
  let parsed name parse fields = Result.bind (text_of name fields) (fun text -> Option.to_result ~none:(`Index (Misshaped name)) (parse text)) in
  let nonempty name = function first :: rest -> Ok (first, rest) | [] -> misshaped name in
  let release = function
    | `Assoc fields ->
        let* version = parsed "version" Apps.App.Version.of_string fields in
        let* hash = parsed "hash" Package.Hash.of_string fields in
        let* file = text_of "file" fields in
        let* size = Result.bind (field "size" fields) (function `Int size when size >= 0 -> Ok size | _ -> misshaped "size") in
        Ok { version; hash; file; size }
    | _ -> misshaped "releases"
  in
  let entry = function
    | `Assoc fields ->
        let* name = parsed "name" Apps.App.Name.of_string fields in
        let* title = text_of "title" fields in
        let* summary = text_of "summary" fields in
        let* author = text_of "author" fields in
        let* key = parsed "key" Key.Public.of_string fields in
        let* kinds =
          Result.bind (texts "kinds" fields) (fun kinds ->
              Result.bind
                (List.fold_right (fun kind rest -> Result.bind rest (fun rest -> Option.fold ~none:(misshaped "kinds") ~some:(fun kind -> Ok (kind :: rest)) (Apps.App.Kind.of_string kind))) kinds (Ok []))
                (nonempty "kinds"))
        in
        let* category = parsed "category" Category.of_string fields in
        let* rights = texts "rights" fields in
        let* tags = texts "tags" fields in
        let* licence = text_of "licence" fields in
        let* icon = Result.bind (field "icon" fields) (function `Null -> Ok None | `String icon -> Ok (Some icon) | _ -> misshaped "icon") in
        let* screenshots = texts "screenshots" fields in
        let* releases =
          Result.bind (field "releases" fields) (function
            | `List items -> Result.bind (List.fold_right (fun item rest -> Result.bind rest (fun rest -> Result.map (fun release -> release :: rest) (release item))) items (Ok [])) (nonempty "releases")
            | _ -> misshaped "releases")
        in
        let* chain = text_of "chain" fields in
        let entry = { name; title; summary; author; key; kinds; category; rights; tags; licence; icon; screenshots; releases; chain } in
        if String.equal (chained entry) chain then Ok entry else Error (`Index (Chain_broken (Apps.App.Name.to_string name)))
    | _ -> misshaped "entries"
  in
  let* json = match Yojson.Safe.from_string text with json -> Ok json | exception Yojson.Json_error report -> Error (`Index (Not_json report)) in
  let* fields = match json with `Assoc fields -> Ok fields | _ -> misshaped "index" in
  let* () = Result.bind (text_of "schema" fields) (fun given -> if String.equal given schema then Ok () else misshaped "schema") in
  let* store = text_of "store" fields in
  let* key = parsed "key" Key.Public.of_string fields in
  let* entries =
    Result.bind (field "entries" fields) (function
      | `List items -> List.fold_right (fun item rest -> Result.bind rest (fun rest -> Result.map (fun entry -> entry :: rest) (entry item))) items (Ok [])
      | _ -> misshaped "entries")
  in
  let* head = Result.bind (field "chain" fields) (function `Assoc chain -> text_of "head" chain | _ -> misshaped "chain") in
  let* signature = parsed "signature" Key.Signature.of_string fields in
  let t = { store; key; entries; head; signature } in
  let* () = if String.equal (print t) text then Ok () else Error (`Index Not_canonical) in
  let* () = if String.equal (headed ~store ~key entries) head then Ok () else Error (`Index (Chain_broken "head")) in
  let* () = if Key.Public.equal key trusted then Ok () else Error (`Index Another_key) in
  Option.fold ~none:(Error (`Index Forged)) ~some:(fun _ -> Ok t) (Key.verified key signature (signed_text head))

let listing package =
  let unlisted why = Error (`Index (Unlisted why)) in
  match List.assoc_opt "store.json" (Package.files package) with
  | None -> unlisted "the package has no store.json"
  | Some text -> (
      let texts = function `List items -> List.filter_map (function `String text -> Some text | _ -> None) items | _ -> [] in
      match Yojson.Safe.from_string text with
      | `Assoc fields -> (
          match (List.assoc_opt "summary" fields, List.assoc_opt "licence" fields) with
          | Some (`String summary), Some (`String licence) -> (
              let screenshots = texts (Option.value ~default:(`List []) (List.assoc_opt "screenshots" fields)) in
              let icon = match List.assoc_opt "icon" fields with Some (`String icon) -> Some icon | _ -> None in
              let kinds = (Package.app package).kinds in
              let category =
                match List.assoc_opt "category" fields with
                | None -> Ok (match List.mem Apps.App.Kind.Game (fst kinds :: snd kinds) with true -> Category.Games | false -> Utilities)
                | Some (`String text) -> Option.to_result ~none:(`Index (Unlisted ("store.json's category " ^ text ^ " is not one of " ^ String.concat ", " (List.map Category.to_string Category.all)))) (Category.of_string text)
                | Some _ -> unlisted "store.json's category is not text"
              in
              match (category, List.find_opt (fun shot -> not (List.mem_assoc shot (Package.files package))) (Option.to_list icon @ screenshots)) with
              | Error error, _ -> Error error
              | Ok _, Some missing -> unlisted ("store.json names " ^ missing ^ ", which the package does not hold")
              | Ok category, None -> Ok { summary; category; licence; tags = texts (Option.value ~default:(`List []) (List.assoc_opt "tags" fields)); icon; screenshots })
          | _ -> unlisted "store.json needs a summary and a licence")
      | _ -> unlisted "store.json is not an object"
      | exception Yojson.Json_error report -> unlisted ("store.json is not JSON: " ^ report))

let published secret ~store existing package ~file ~icon ~screenshots =
  let ( let* ) = Result.bind in
  let key = Key.Secret.public secret in
  let* () = Option.fold ~none:(Ok ()) ~some:(fun (index : t) -> if Key.Public.equal index.key key then Ok () else Error (`Index Another_key)) existing in
  let* (listed : listing) = listing package in
  let app = Package.app package in
  let release = { version = app.version; hash = Package.hash package; file; size = Package.size package } in
  let before = Option.fold ~none:[] ~some:(fun (index : t) -> index.entries) existing in
  let* releases =
    match List.find_opt (fun (entry : entry) -> entry.name = app.name) before with
    | None -> Ok (release, [])
    | Some entry -> (
        let newest = fst entry.releases in
        match compare (app.version.major, app.version.minor, app.version.patch) (newest.version.major, newest.version.minor, newest.version.patch) with
        | ordered when ordered > 0 -> Ok (release, fst entry.releases :: snd entry.releases)
        | _ -> Error (`Index (Not_newer { listed = Apps.App.Version.to_string newest.version; given = Apps.App.Version.to_string app.version })))
  in
  let* author = Option.to_result ~none:(`Index (Unlisted "the package is not signed: sign it with teaide app sign first")) (Package.seal package) in
  let entry =
    {
      name = app.name;
      title = app.title;
      summary = listed.summary;
      author = app.author;
      key = author.key;
      kinds = app.kinds;
      category = listed.category;
      rights = Apps.App.lines app;
      tags = listed.tags;
      licence = listed.licence;
      icon;
      screenshots;
      releases;
      chain = "";
    }
  in
  let entries =
    List.sort
      (fun (a : entry) (b : entry) -> String.compare (Apps.App.Name.to_string a.name) (Apps.App.Name.to_string b.name))
      ({ entry with chain = chained entry } :: List.filter (fun (entry : entry) -> entry.name <> app.name) before)
  in
  let head = headed ~store ~key entries in
  Ok { store; key; entries; head; signature = Key.sign secret (signed_text head) }

let find t name = List.find_opt (fun (entry : entry) -> entry.name = name) t.entries
let latest (entry : entry) = fst entry.releases
let authors t = List.fold_left (fun authors (entry : entry) -> Authors.bound authors ~handle:entry.author entry.key) Authors.empty t.entries

let explained = function
  | Not_json report -> "The store's index is not JSON: " ^ report
  | Misshaped field -> "The store's index has no proper " ^ field ^ "."
  | Not_canonical -> "The store's index is not in the form TeaIDE writes, so it was changed by hand."
  | Chain_broken "head" -> "The store's index chain does not add up: an entry was added, removed or changed."
  | Chain_broken name -> "The store's entry for " ^ name ^ " does not match its chain."
  | Another_key -> "The store's index is signed by a key other than the one your settings trust for it."
  | Forged -> "The store's index signature does not match its chain."
  | Unlisted why -> "The package cannot be listed: " ^ why ^ "."
  | Not_newer { listed; given } -> "The store already lists version " ^ listed ^ ", and this package is " ^ given ^ "; raise its version."
