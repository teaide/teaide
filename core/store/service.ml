open Jsonkit.Primitives

type t = {
  log : Log.t;
  session : Protocol.session_id;
  config : string;
  changed : unit -> unit;
  mutable read : (Catalog.t * float) option;
  mutable hub : Integration.Hub.t option;
  asking : (Protocol.consent_call, unit) Hashtbl.t;  (** The cards the person has not answered yet: asked again, one stays one. *)
}

let create log ~session ~config ~changed = { log; session; config; changed; read = None; hub = None; asking = Hashtbl.create 4 }

let catalog t =
  Lwt.map
    (Result.map (fun catalog ->
         t.read <- Some (catalog, Unix.gettimeofday ());
         catalog))
    (Catalog.read ~config:t.config)

let ordered (version : Apps.App.Version.t) = (version.major, version.minor, version.patch)

let journaled t body =
  ignore (Log.append t.log ~session:t.session body);
  t.changed ()

let served t (installed : Installed.t) =
  match (installed.grant, installed.app.server, t.hub) with
  | Consented _, Some server, Some hub ->
      let folder = Filename.concat (Storage.folder (Storage.of_app ~config:t.config installed.app.name)) "server" in
      let rec made path = match Sys.file_exists path with true -> () | false -> made (Filename.dirname path); Unix.mkdir path 0o755 in
      made folder;
      let transport, needs =
        match server.program with
        | Local local ->
            let version = Apps.App.Version.to_string local.version in
            let command, args =
              match local.registry with
              | Npm -> ("npx", ("-y" :: (local.package ^ "@" ^ version) :: local.args))
              | Pypi -> ("uvx", (local.package ^ "==" ^ version) :: local.args)
            in
            ( Integration.Config.Stdio { command; args; env = List.map (fun variable -> (variable, [ Integration.Config.Secret variable ])) local.secrets },
              local.secrets )
        | Remote remote -> (
            let url = Option.value ~default:remote.url (Sys.getenv_opt ("TEAIDE_REMOTE_" ^ String.uppercase_ascii (Apps.App.Name.to_string server.name))) in
            match remote.sign_in with
            | Oauth -> (Integration.Config.Http { url; credential = Oauth Registered }, [])
            | Token variable -> (Http { url; credential = Kept variable }, [ variable ])
            | Anonymous -> (Http { url; credential = Anonymous }, []))
      in
      Integration.Hub.bring hub
        { name = Apps.App.Name.to_string server.name; title = installed.app.title; transport; needs; folder; keeps = Installed.secrets ~config:t.config installed.app.name }
  | (Consented _ | Unasked), _, _ -> ()

let proposed t (proposal : Proposal.t) =
  let app = Package.app proposal.package in
  match Proposal.card proposal with
  | None -> (
      match Proposal.carried ~config:t.config proposal Not_asked with
      | Ok (installed, body) ->
          journaled t body;
          served t installed;
          `Done (app.title ^ " " ^ Apps.App.Version.to_string app.version ^ " is installed; its rights did not grow.")
      | Error (`Installed error) -> `Failed (Installed.explained error))
  | Some call ->
      if not (Hashtbl.mem t.asking call) then (
        Hashtbl.replace t.asking call ();
        Lwt.async (fun () ->
            Lwt.map
              (fun answer ->
                Hashtbl.remove t.asking call;
                match (answer : Device.consent) with
                | Agrees -> (
                    match Proposal.carried ~config:t.config proposal Agreed with
                    | Ok (installed, body) ->
                        journaled t body;
                        served t installed
                    | Error (`Installed error) -> Option.iter (fun hub -> Integration.Hub.noted hub ~integration:"store" [ Installed.explained error ]) t.hub)
                | Declines -> ())
              (Consent.ask t.log ~session:t.session For_teaide (Plain call))));
      `Asked
        (match proposal.step with
        | Fresh _ -> "Install " ^ app.title ^ "? Its rights are on the card in your queue."
        | Grown _ | Narrowed _ -> "Update " ^ app.title ^ "? It asks for more; the new rights are on the card in your queue.")

let install t name =
  Lwt.bind (catalog t) (function
    | Error (`Sources error) -> Lwt.return_error (Sources.explained error)
    | Ok catalog ->
        Lwt.map
          (function
            | Error (`Proposal error) -> Error (Proposal.explained error)
            | Ok proposal -> ( match proposed t proposal with `Asked said | `Done said -> Ok said | `Failed why -> Error why))
          (Proposal.install ~config:t.config catalog (Listed name)))

let updates t chosen =
  Lwt.bind (catalog t) (function
    | Error (`Sources error) -> Lwt.return [ (None, `Failed (Sources.explained error)) ]
    | Ok catalog ->
        Lwt_list.map_s
          (fun (installed : Installed.t) ->
            Lwt.map
              (fun proposal ->
                ( Some installed,
                  match proposal with
                  | Error (`Proposal (Proposal.Up_to_date _)) -> `Current
                  | Error (`Proposal error) -> `Failed (Proposal.explained error)
                  | Ok proposal -> proposed t proposal ))
              (Proposal.update ~config:t.config catalog installed))
          (List.filter chosen (Installed.all ~config:t.config)))

let update_all t =
  Lwt.map
    (fun results ->
      let count kind = List.length (List.filter (fun (_, result) -> kind result) results) in
      let done_ = count (function `Done _ -> true | `Asked _ | `Current | `Failed _ -> false)
      and asked = count (function `Asked _ -> true | `Done _ | `Current | `Failed _ -> false)
      and failed = List.filter_map (fun (_, result) -> match result with `Failed why -> Some why | `Done _ | `Asked _ | `Current -> None) results in
      match (results, done_, asked, failed) with
      | [], _, _, _ -> "No apps are installed from a store."
      | _, 0, 0, [] -> "Every app is up to date."
      | _ ->
          String.concat " "
            (List.filter (fun part -> part <> "")
               [
                 (match done_ with 0 -> "" | 1 -> "1 app is updated." | n -> string_of_int n ^ " apps are updated.");
                 (match asked with 0 -> "" | 1 -> "1 update asks for more rights: see the card in your queue." | n -> string_of_int n ^ " updates ask for more rights: see the cards in your queue.");
                 String.concat " " failed;
               ]))
    (updates t (fun _ -> true))

let cached t =
  (match t.read with
  | Some (_, at) when Unix.gettimeofday () -. at < 5. -> ()
  | Some _ | None -> Lwt.async (fun () -> Lwt.map ignore (catalog t)));
  Option.fold ~none:[] ~some:(fun ((catalog : Catalog.t), _) -> List.concat_map (fun (listed : Catalog.listed) -> listed.index.entries) catalog.listed) t.read

let listed t =
  Lwt.map
    (function
      | Ok (catalog : Catalog.t) -> List.concat_map (fun (listed : Catalog.listed) -> List.map (fun (entry : Index.entry) -> Apps.App.Name.to_string entry.name) listed.index.entries) catalog.listed
      | Error (`Sources _) -> [])
    (catalog t)

(** Why a call did nothing. *)
type refusal = { code : string; why : string } [@@deriving to_json]

type searched = {
  words : string option; [@option] [@description "Words the app's name, title, summary or tags hold; empty lists everything."]
  kind : Apps.App.Kind.t option; [@option] [@description "view, canvas, server, filesystem, agent, layer or game."]
}
[@@deriving json, jsonschema]

type named = { name : Derived.Words.t [@description "The app, such as snake, or store/snake."] } [@@deriving json, jsonschema]
type updated = { name : string option [@option] [@description "One installed app; none updates them all."] } [@@deriving json, jsonschema]

type removed = {
  name : Derived.Words.t; [@description "The installed app."]
  data : Installed.data; [@description "keep or delete."]
}
[@@deriving json, jsonschema]

type said = { said : string } [@@deriving to_json]

(** An app as its store lists it, with what of it is installed. *)
type entry = {
  icon : string option;
  category : string;
  name : string;
  title : string;
  summary : string;
  author : string;
  store : string;
  kinds : Apps.App.Kind.t list;
  tags : string list;
  licence : string;
  version : string;
  size : int;
  installed : string option;
  opens : string option;
  update : string option;
  feeds : string option; [@option] [@drop_default]
}
[@@deriving to_json]

type store = { name : string; title : string; apps : int } [@@deriving to_json]
type unread = { store : string; why : string } [@@deriving to_json]
type found = { stores : store list; pinned : bool; unread : unread list; apps : entry list } [@@deriving to_json]
type release = { version : string; size : int; hash : string } [@@deriving to_json]

(** What an app's page says beside its entry. *)
type page = {
  page : Page.t option; [@option] [@drop_default]
  server : string option;
  rights : string list;
  key : string;
  seal : Verdict.Told.t;
  releases : release list;
  screenshots : string list;
  data : int option;
}
[@@deriving to_json]

(** A value an installed app's server asks for, as the person sees it. *)
type asked = { variable : string; label : string; placeholder : string } [@@deriving to_json]

(** How an installed app's server is connected: by signing in with OAuth on the vendor's site, a token made there
    (the page that makes one, if its author named it), values typed in, or the person's own sign-in on this machine. *)
type joined =
  | Signs_in [@name "oauth"]
  | Token of { variable : string; site : string; link : string option; [@option] placeholder : string } [@name "token"]
  | Fields of { fields : asked list } [@name "fields"]
  | Own of { how : string } [@name "own"]
[@@deriving to_json]

(** What a connected app opens on: rows the Store reads from its server (First), or its own entry. *)
type opening = Rows [@name "rows"] | Entry [@name "entry"] [@@deriving to_json] [@@compact_variants]

(** What connecting an installed app takes: the integration its server serves as, how, and what it opens on. *)
type connecting = { integration : string; joined : joined; first : opening } [@@deriving to_json]

type app = {
  name : string;
  title : string;
  icon : string option; [@option] [@drop_default]
  page : Page.t option; [@option] [@drop_default]
  connect : connecting option; [@option] [@drop_default]
  opens : string;
  version : string;
  author : string;
  kinds : Apps.App.Kind.t list;
  source : string;
  seal : Verdict.Told.t;
  granted : bool;
  data : int;
  update : string option;
}
[@@deriving to_json]

type apps = { apps : app list } [@@deriving to_json]

(** What an installed app's store.json holds for its page. *)
type sold = { page : Derived.Foreign.t option; [@option] icon : string option [@option] } [@@deriving of_json]
type outcome = { name : string option; result : string } [@@deriving to_json]
type outcomes = { apps : outcome list } [@@deriving to_json]

let host t hub =
  t.hub <- Some hub;
  List.iter (served t) (Installed.all ~config:t.config);
  let refused code why = Error (refusal_to_json { code; why } :> Yojson.Safe.t) in
  let unread (`Sources error) = Lwt.return (refused "sources_unread" (Sources.explained error)) in
  let kinds (first, rest) = first :: rest in
  let newer latest installed =
    match compare (ordered latest) (ordered installed) > 0 with true -> Some (Apps.App.Version.to_string latest) | false -> None
  in
  let used (installed : Installed.t) = Storage.used (Storage.of_app ~config:t.config installed.app.name) in
  let pictured (source : Sources.t) path =
    let kind = match Filename.extension path with ".svg" -> "image/svg+xml" | ".jpg" | ".jpeg" -> "image/jpeg" | _ -> "image/png" in
    Lwt.map (Result.fold ~error:(fun _ -> None) ~ok:(fun bytes -> Some ("data:" ^ kind ^ ";base64," ^ Base64.encode_string bytes))) (Sources.fetched source path)
  in
  let listing (source : Sources.t) (entry : Index.entry) =
    let latest = Index.latest entry in
    let installed = Installed.find ~config:t.config entry.name in
    Lwt.map
      (fun icon ->
        {
          icon;
          category = Index.Category.to_string entry.category;
          name = Apps.App.Name.to_string entry.name;
          title = entry.title;
          summary = entry.summary;
          author = entry.author;
          store = source.name;
          kinds = kinds entry.kinds;
          tags = entry.tags;
          licence = entry.licence;
          version = Apps.App.Version.to_string latest.version;
          size = latest.size;
          installed = Option.map (fun (installed : Installed.t) -> Apps.App.Version.to_string installed.app.version) installed;
          opens = Option.map (fun (installed : Installed.t) -> fst installed.app.entries) installed;
          update = Option.bind installed (fun (installed : Installed.t) -> newer latest.version installed.app.version);
          feeds = Option.bind entry.page (fun (page : Page.t) -> page.feeds);
        })
      (Option.fold ~none:Lwt.return_none ~some:(pictured source) entry.icon)
  in
  let search { words; kind } ~given:_ =
    Lwt.bind (catalog t)
      (Result.fold ~error:unread ~ok:(fun (catalog : Catalog.t) ->
           Lwt.map
             (fun apps ->
               Ok
                 (found_to_json
                    {
                      stores =
                        List.map
                          (fun (listed : Catalog.listed) -> { name = listed.source.name; title = listed.index.store; apps = List.length listed.index.entries })
                          catalog.listed;
                      pinned = (match catalog.policy with Pinned _ -> true | Open _ -> false);
                      unread = List.map (fun (store, why) -> { store; why }) catalog.unread;
                      apps;
                    }
                   :> Yojson.Safe.t))
             (Lwt_list.map_p (fun (source, entry) -> listing source entry) (Catalog.search catalog ~words:(Option.value ~default:"" words) ~kind))))
  in
  let paged ({ name } : named) ~given:_ =
    let name = (name :> string) in
    Lwt.bind (catalog t)
      (Result.fold ~error:unread ~ok:(fun catalog ->
           Option.fold (Catalog.entry catalog name)
             ~none:(Lwt.return (refused "not_listed" ("No store in your settings lists " ^ name ^ ".")))
             ~some:(fun (source, (entry : Index.entry)) ->
               Lwt.map
                 (fun ((shots, listed), package) ->
                   let installed = Installed.find ~config:t.config entry.name in
                   let judged package : Verdict.Told.t =
                     let verdict = Verdict.of_package (Catalog.authors ~listed:(Index.latest entry).hash ~config:t.config catalog) ~listed:(Some (Index.latest entry).hash) package in
                     let told = { (Verdict.told verdict) with said = Some (Verdict.said verdict) } in
                     match verdict with Mismatch _ -> { told with seal = Refused } | Verified _ | Unknown_author _ | Unsigned -> told
                   in
                   let page =
                     {
                       page = entry.page;
                       server =
                         Option.map
                           (fun (server : Apps.App.Server.t) ->
                             match server.program with
                             | Local local -> local.package ^ " " ^ Apps.App.Version.to_string local.version
                             | Remote remote -> remote.url)
                           (Option.bind (Result.to_option package) (fun package -> (Package.app package).server));
                       rights = entry.rights;
                       key = Key.Public.to_string entry.key;
                       seal =
                         Result.fold
                           ~error:(fun _ : Verdict.Told.t -> { seal = Unsigned; author = None; key = None; said = Some "The package could not be fetched from its store." })
                           ~ok:judged package;
                       releases =
                         List.map
                           (fun (release : Index.release) ->
                             { version = Apps.App.Version.to_string release.version; size = release.size; hash = Package.Hash.to_string release.hash })
                           (fst entry.releases :: snd entry.releases);
                       screenshots = List.filter_map Fun.id shots;
                       data = Option.map used installed;
                     }
                   in
                   Ok (Derived.merged ~own:[] (page_to_json page) (entry_to_json listed :> Yojson.Safe.t)))
                 (Lwt.both (Lwt.both (Lwt_list.map_s (pictured source) entry.screenshots) (listing source entry)) (Catalog.package source entry)))))
  in
  let installed () ~given:_ =
    let selling (installed : Installed.t) =
      let folder = Installed.code ~config:t.config installed.app.name in
      Option.fold ~none:(None, None)
        ~some:(fun ({ page; icon } : sold) ->
          ( Option.bind page (fun page -> Result.to_option (Page.read (Derived.Foreign.given page))),
            Option.bind icon (fun icon ->
                Option.map
                  (fun bytes -> "data:" ^ (match Filename.extension icon with ".svg" -> "image/svg+xml" | _ -> "image/png") ^ ";base64," ^ Base64.encode_string bytes)
                  (Disk.read (Filename.concat folder icon))) ))
        (Option.bind (Disk.read (Filename.concat folder "store.json")) (fun text -> Result.to_option (Derived.parsed sold_of_json text)))
    in
    let connecting (installed : Installed.t) (page : Page.t option) =
      Option.bind installed.app.server (fun (server : Apps.App.Server.t) ->
          let integration = Apps.App.Name.to_string server.name in
          let shown joined = Some { integration; joined; first = (if List.mem integration First.integrations then Rows else Entry) } in
          let said = Option.bind page (fun (page : Page.t) -> page.connect) in
          match server.program with
          | Remote { sign_in = Oauth; _ } -> shown Signs_in
          | Remote { sign_in = Anonymous; _ } -> None
          | Remote { sign_in = Token variable; host; _ } -> (
              match said with
              | Some (Token { site; link; placeholder }) -> shown (Token { variable; site; link = Some link; placeholder })
              | Some (Fields _ | Own_sign_in _) | None -> shown (Token { variable; site = host; link = None; placeholder = "" }))
          | Local { secrets = first :: rest; _ } ->
              let labelled variable =
                Option.value ~default:{ variable; label = variable; placeholder = "" }
                  (Option.bind said (function
                    | Page.Fields (given, more) ->
                        Option.map
                          (fun (field : Page.field) -> { variable; label = field.label; placeholder = field.placeholder })
                          (List.find_opt (fun (field : Page.field) -> field.secret = variable) (given :: more))
                    | Token _ | Own_sign_in _ -> None))
              in
              shown (Fields { fields = List.map labelled (first :: rest) })
          | Local { secrets = []; uses = _ :: _; _ } ->
              shown
                (Own
                   {
                     how =
                       Option.value ~default:(installed.app.title ^ " uses your own sign-in on this computer.")
                         (Option.bind said (function Page.Own_sign_in how -> Some how | Token _ | Fields _ -> None));
                   })
          | Local { secrets = []; uses = []; _ } -> None)
    in
    Lwt.map
      (fun catalog ->
        Ok
          (apps_to_json
             {
               apps =
                 List.map
                   (fun (installed : Installed.t) ->
                     let name = Apps.App.Name.to_string installed.app.name in
                     let page, icon = selling installed in
                     {
                       name;
                       title = installed.app.title;
                       icon;
                       page;
                       connect = connecting installed page;
                       opens = fst installed.app.entries;
                       version = Apps.App.Version.to_string installed.app.version;
                       author = installed.app.author;
                       kinds = kinds installed.app.kinds;
                       source = installed.source;
                       seal = Verdict.told installed.verdict;
                       granted = (match installed.grant with Consented _ -> true | Unasked -> false);
                       data = used installed;
                       update =
                         Option.bind (Result.to_option catalog) (fun catalog ->
                             Option.bind (Catalog.entry catalog (installed.source ^ "/" ^ name)) (fun (_, entry) ->
                                 newer (Index.latest entry).version installed.app.version));
                     })
                   (Installed.all ~config:t.config);
             }
            :> Yojson.Safe.t))
      (catalog t)
  in
  let installing ({ name } : named) ~given:_ =
    Lwt.map (Result.fold ~ok:(fun said -> Ok (said_to_json { said } :> Yojson.Safe.t)) ~error:(refused "not_installed")) (install t (name :> string))
  in
  let updating ({ name } : updated) ~given:_ =
    Lwt.map
      (fun results ->
        Ok
          (outcomes_to_json
             {
               apps =
                 List.map
                   (fun (installed, result) ->
                     {
                       name = Option.map (fun (installed : Installed.t) -> Apps.App.Name.to_string installed.app.name) installed;
                       result = (match result with `Done said | `Asked said -> said | `Current -> "up to date" | `Failed why -> why);
                     })
                   results;
             }
            :> Yojson.Safe.t))
      (updates t (fun (installed : Installed.t) -> Option.fold ~none:true ~some:(String.equal (Apps.App.Name.to_string installed.app.name)) name))
  in
  let removing ({ name; data } : removed) ~given:_ =
    Lwt.return
      (Option.fold
         (Apps.App.Name.of_string (name :> string))
         ~none:(refused "no_name" "Name an installed app.")
         ~some:(fun name ->
           Option.fold
             (Installed.find ~config:t.config name)
             ~none:(refused "not_installed" (Apps.App.Name.to_string name ^ " is not installed."))
             ~some:(fun (installed : Installed.t) ->
               Result.fold
                 (Installed.remove ~config:t.config installed data)
                 ~error:(fun (`Installed error) -> refused "not_removed" (Installed.explained error))
                 ~ok:(fun () ->
                   journaled t (Installed.removed installed data);
                   Option.iter
                     (fun (server : Apps.App.Server.t) -> Option.iter (fun hub -> Integration.Hub.withdraw hub (Apps.App.Name.to_string server.name)) t.hub)
                     installed.app.server;
                   let kept = match data with Installed.Keep_data -> "; its data is kept." | Delete_data -> ", with its data." in
                   Ok (said_to_json { said = installed.app.title ^ " is removed" ^ kept } :> Yojson.Safe.t)))))
  in
  let first ({ name } : named) ~given:_ =
    let name = (name :> string) in
    let serving =
      Option.bind
        (Option.bind (Apps.App.Name.of_string name) (fun name -> Installed.find ~config:t.config name))
        (fun (installed : Installed.t) -> Option.map (fun (server : Apps.App.Server.t) -> Apps.App.Name.to_string server.name) installed.app.server)
    in
    Option.fold serving
      ~none:(Lwt.return (refused "not_installed" (name ^ " is not installed, or brings no server.")))
      ~some:(fun integration ->
        Option.fold
          ~none:(Lwt.return (refused "no_first_screen" (name ^ " has no first screen of its own.")))
          ~some:
            (Lwt.map
               (Result.fold
                  ~ok:(fun screen -> Ok (First.to_json screen :> Yojson.Safe.t))
                  ~error:(fun (`First error) -> refused "first_screen" (First.explained error))))
          (First.screen ~integration ~call:(fun tool arguments ->
               Lwt.map (Result.map_error (fun error -> Yojson.Basic.to_string (Integration.Hub.error_to_json error))) (Integration.Hub.call hub ~integration ~tool arguments))))
  in
  let naming = { Derived.schema = named_jsonschema; of_json = named_of_json } in
  Integration.Hub.host hub ~name:"store" ~title:"IDE Store" ~category:"TeaIDE"
    ~changed:(fun () -> fst (Lwt.wait ()))
    [
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"search"
        ~about:
          "Searches the stores in the person's settings for apps. Answers {stores, pinned, unread, apps: [{name, title, summary, author, store, kinds, tags, version, installed, update, feeds}]}, where feeds \
           is what the app brings to Waiting for you, when it brings anything."
        Reads
        { schema = searched_jsonschema; of_json = searched_of_json }
        search;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"app"
        ~about:"An app's page in its store: everything search gives, with its rights as the consent card lists them, its seal, its releases and screenshots."
        Reads naming paged;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"first"
        ~about:"An installed app's first screen: what its server says now, as rows, made by the read-only calls the Store knows for that vendor. Answers {title, count, rows}."
        Reads naming first;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"installed" ~about:"The apps installed for the person, with their seal, data size and any newer version." Reads Derived.nothing installed;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"install"
        ~about:
          "Proposes installing an app from a store. It never installs by itself: the person gets a consent card with the app's rights and seal, and it is installed only when they allow it. Answers {said}."
        Reads naming installing;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"update"
        ~about:
          "Updates installed apps from their stores: an update whose rights do not grow is done at once, one whose rights grow is proposed on a consent card listing only the new rights."
        Reads
        { schema = updated_jsonschema; of_json = updated_of_json }
        updating;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"remove" ~about:"Removes an installed app, keeping or deleting its data." Changes
        { schema = removed_jsonschema; of_json = removed_of_json }
        removing;
    ]
