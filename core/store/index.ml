module Category = struct
  type t =
    | Developer_tools [@name "developer-tools"]
    | Browser [@name "browser"]
    | Docs [@name "docs"]
    | Productivity [@name "productivity"]
    | Games [@name "games"]
    | Utilities [@name "utilities"]
  [@@deriving json] [@@compact_variants]

  let all = [ Developer_tools; Browser; Docs; Productivity; Games; Utilities ]
  let to_string category = Derived.Word.said to_json category
  let of_string text = Derived.Word.read of_json text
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
  page : Page.t option;
  releases : release * release list;
  chain : string;
}

type t = { store : string; key : Key.Public.t; entries : entry list; head : string; signature : Key.Signature.t }
type listing = { summary : string; category : Category.t; tags : string list; licence : string; icon : string option; screenshots : string list; page : Page.t option }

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
(** The index as it is written and signed: field order is part of what is hashed. *)
module Wire = struct
  open Jsonkit.Primitives

  type release = { version : string; hash : string; file : string; size : int } [@@deriving json]

  (** What an entry's chain begins from. *)
  type core = {
    name : string;
    title : string;
    summary : string;
    author : string;
    key : string;
    kinds : string list;
    category : string;
    rights : string list;
    tags : string list;
    licence : string;
    icon : string option; [@option]
    screenshots : string list;
    page : Page.t option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type entry = {
    name : string;
    title : string;
    summary : string;
    author : string;
    key : string;
    kinds : string list;
    category : string;
    rights : string list;
    tags : string list;
    licence : string;
    icon : string option; [@option]
    screenshots : string list;
    page : Page.t option; [@option] [@drop_default]
    releases : release list;
    chain : string;
  }
  [@@deriving json]

  type header = { schema : string; store : string; key : string } [@@deriving to_json]
  type chain = { algorithm : string; head : string } [@@deriving json]
  type t = { schema : string; store : string; key : string; entries : entry list; chain : chain; signature : string } [@@deriving json]

  (** What a package's store.json lists, each field read only when it has its type. *)
  module Listed = struct
    open Derived.Lenient

    type t = {
      summary : string option; [@option]
      licence : string option; [@option]
      screenshots : string list option; [@option]
      icon : string option; [@option]
      tags : string list option; [@option]
      category : Derived.Foreign.t option; [@option] [@drop_default]
      page : Derived.Foreign.t option; [@option] [@drop_default]
    }
    [@@deriving of_json]
  end
end

let release_json (release : release) : Wire.release =
  { version = Apps.App.Version.to_string release.version; hash = Package.Hash.to_string release.hash; file = release.file; size = release.size }

let chained (entry : entry) =
  List.fold_left
    (fun previous release -> digest (previous ^ "\n" ^ digest (Yojson.Basic.to_string (Wire.release_to_json (release_json release)))))
    (digest
       ("teaide-store/1 entry\n"
       ^ Yojson.Basic.to_string
           (Wire.core_to_json
              {
                name = Apps.App.Name.to_string entry.name;
                title = entry.title;
                summary = entry.summary;
                author = entry.author;
                key = Key.Public.to_string entry.key;
                kinds = List.map Apps.App.Kind.to_string (fst entry.kinds :: snd entry.kinds);
                category = Category.to_string entry.category;
                rights = entry.rights;
                tags = entry.tags;
                licence = entry.licence;
                icon = entry.icon;
                screenshots = entry.screenshots;
                page = entry.page;
              })))
    (List.rev (fst entry.releases :: snd entry.releases))

let header ~store ~key = Yojson.Basic.to_string (Wire.header_to_json { schema; store; key = Key.Public.to_string key })
let headed ~store ~key entries = List.fold_left (fun previous (entry : entry) -> digest (previous ^ "\n" ^ entry.chain)) (digest ("teaide-store/1 index\n" ^ header ~store ~key)) entries
let signed_text head = "teaide-store/1\n" ^ head

let print t =
  Yojson.Basic.to_string
    (Wire.to_json
       {
         schema;
         store = t.store;
         key = Key.Public.to_string t.key;
         entries =
           List.map
             (fun (entry : entry) : Wire.entry ->
               {
                 name = Apps.App.Name.to_string entry.name;
                 title = entry.title;
                 summary = entry.summary;
                 author = entry.author;
                 key = Key.Public.to_string entry.key;
                 kinds = List.map Apps.App.Kind.to_string (fst entry.kinds :: snd entry.kinds);
                 category = Category.to_string entry.category;
                 rights = entry.rights;
                 tags = entry.tags;
                 licence = entry.licence;
                 icon = entry.icon;
                 screenshots = entry.screenshots;
                 page = entry.page;
                 releases = List.map release_json (fst entry.releases :: snd entry.releases);
                 chain = entry.chain;
               })
             t.entries;
         chain = { algorithm = "sha256"; head = t.head };
         signature = Key.Signature.to_string t.signature;
       })
  ^ "\n"

let read ~trusted text =
  let ( let* ) = Result.bind in
  let misshaped field = Error (`Index (Misshaped field)) in
  let parsed name parse text = Option.to_result ~none:(`Index (Misshaped name)) (parse text) in
  let nonempty name = function first :: rest -> Ok (first, rest) | [] -> misshaped name in
  let each read items = List.fold_right (fun item rest -> Result.bind rest (fun rest -> Result.map (fun item -> item :: rest) (read item))) items (Ok []) in
  let release (release : Wire.release) =
    let* version = parsed "version" Apps.App.Version.of_string release.version in
    let* hash = parsed "hash" Package.Hash.of_string release.hash in
    let* size = if release.size >= 0 then Ok release.size else misshaped "size" in
    Ok { version; hash; file = release.file; size }
  in
  let entry (entry : Wire.entry) =
    let* name = parsed "name" Apps.App.Name.of_string entry.name in
    let* key = parsed "key" Key.Public.of_string entry.key in
    let* kinds = Result.bind (each (parsed "kinds" Apps.App.Kind.of_string) entry.kinds) (nonempty "kinds") in
    let* category = parsed "category" Category.of_string entry.category in
    let* releases = Result.bind (each release entry.releases) (nonempty "releases") in
    let entry =
      {
        name;
        title = entry.title;
        summary = entry.summary;
        author = entry.author;
        key;
        kinds;
        category;
        rights = entry.rights;
        tags = entry.tags;
        licence = entry.licence;
        icon = entry.icon;
        screenshots = entry.screenshots;
        page = entry.page;
        releases;
        chain = entry.chain;
      }
    in
    if String.equal (chained entry) entry.chain then Ok entry else Error (`Index (Chain_broken (Apps.App.Name.to_string name)))
  in
  let* json = match Yojson.Safe.from_string text with json -> Ok json | exception Yojson.Json_error report -> Error (`Index (Not_json report)) in
  let* wire = Result.map_error (fun (`Derived _) -> `Index (Misshaped "index")) (Derived.read Wire.of_json json) in
  let* () = if String.equal wire.schema schema then Ok () else misshaped "schema" in
  let* key = parsed "key" Key.Public.of_string wire.key in
  let* entries = each entry wire.entries in
  let* signature = parsed "signature" Key.Signature.of_string wire.signature in
  let t = { store = wire.store; key; entries; head = wire.chain.head; signature } in
  let* () = if String.equal (print t) text then Ok () else Error (`Index Not_canonical) in
  let* () = if String.equal (headed ~store:wire.store ~key entries) wire.chain.head then Ok () else Error (`Index (Chain_broken "head")) in
  let* () = if Key.Public.equal key trusted then Ok () else Error (`Index Another_key) in
  Option.fold ~none:(Error (`Index Forged)) ~some:(fun _ -> Ok t) (Key.verified key signature (signed_text wire.chain.head))

let listing package =
  let unlisted why = Error (`Index (Unlisted why)) in
  match List.find_map (function "store.json", value -> Some value | _ -> None) (Package.files package) with
  | None -> unlisted "the package has no store.json"
  | Some text -> (
      match Derived.parsed Wire.Listed.of_json text with
      | Ok { summary = Some summary; licence = Some licence; screenshots; icon; tags; category; page } -> (
          let screenshots = Option.value ~default:[] screenshots in
          let kinds = (Package.app package).kinds in
          let category =
            match Option.map (Derived.Foreign.read Jsonkit.Primitives.string_of_json) category with
            | None -> Ok (match List.mem Apps.App.Kind.Game (fst kinds :: snd kinds) with true -> Category.Games | false -> Utilities)
            | Some (Ok text) -> Option.to_result ~none:(`Index (Unlisted ("store.json's category " ^ text ^ " is not one of " ^ String.concat ", " (List.map Category.to_string Category.all)))) (Category.of_string text)
            | Some (Error _) -> unlisted "store.json's category is not text"
          in
          let page =
            Option.fold ~none:(Ok None)
              ~some:(fun page -> Result.map_error (fun (`Page why) -> `Index (Unlisted ("store.json's page: " ^ why))) (Result.map Option.some (Page.read (Derived.Foreign.given page))))
              page
          in
          match (category, page, List.find_opt (fun shot -> not (List.mem_assoc shot (Package.files package))) (Option.to_list icon @ screenshots)) with
          | Error error, _, _ | _, Error error, _ -> Error error
          | Ok _, Ok _, Some missing -> unlisted ("store.json names " ^ missing ^ ", which the package does not hold")
          | Ok category, Ok page, None -> Ok { summary; category; licence; tags = Option.value ~default:[] tags; icon; screenshots; page })
      | Ok _ -> unlisted "store.json needs a summary and a licence"
      | Error _ -> (
          match Yojson.Safe.from_string text with
          | _ -> unlisted "store.json is not an object"
          | exception Yojson.Json_error report -> unlisted ("store.json is not JSON: " ^ report)))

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
      page = listed.page;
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
