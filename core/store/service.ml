type t = {
  log : Log.t;
  session : Protocol.session_id;
  config : string;
  changed : unit -> unit;
  mutable read : (Catalog.t * float) option;
  mutable hub : Integration.Hub.t option;
}

let create log ~session ~config ~changed = { log; session; config; changed; read = None; hub = None }

let catalog t =
  Lwt.map
    (Result.map (fun catalog ->
         t.read <- Some (catalog, Unix.gettimeofday ());
         catalog))
    (Catalog.read ~config:t.config)

let failed code why = `Assoc [ ("code", `String code); ("why", `String why) ]
let strings items = `List (List.map (fun item -> `String item) items)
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
      let command, args = Apps.App.Server.command server in
      Integration.Hub.bring hub { name = Apps.App.Name.to_string server.name; title = installed.app.title; command; args; folder }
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
      Lwt.async (fun () ->
          Lwt.map
            (function
              | Device.Agrees -> (
                  match Proposal.carried ~config:t.config proposal Agreed with
                  | Ok (installed, body) ->
                      journaled t body;
                      served t installed
                  | Error (`Installed error) -> Option.iter (fun hub -> Integration.Hub.noted hub ~integration:"store" [ Installed.explained error ]) t.hub)
              | Declines -> ())
            (Consent.ask t.log ~session:t.session For_teaide (Plain call)));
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

let host t hub =
  t.hub <- Some hub;
  List.iter (served t) (Installed.all ~config:t.config);
  let text arguments key = match arguments with `Assoc fields -> (match List.assoc_opt key fields with Some (`String text) -> Some text | _ -> None) | _ -> None in
  let pictured (source : Sources.t) path =
    let kind = match Filename.extension path with ".svg" -> "image/svg+xml" | ".jpg" | ".jpeg" -> "image/jpeg" | _ -> "image/png" in
    Lwt.map (Result.fold ~error:(fun _ -> None) ~ok:(fun bytes -> Some (`String ("data:" ^ kind ^ ";base64," ^ Base64.encode_string bytes)))) (Sources.fetched source path)
  in
  let entry_json (source : Sources.t) (entry : Index.entry) =
    let latest = Index.latest entry in
    let installed = Installed.find ~config:t.config entry.name in
    Lwt.map
      (fun icon ->
        [
          ("icon", Option.value ~default:`Null icon);
          ("category", `String (Index.Category.to_string entry.category));
          ("name", `String (Apps.App.Name.to_string entry.name));
          ("title", `String entry.title);
          ("summary", `String entry.summary);
          ("author", `String entry.author);
          ("store", `String source.name);
          ("kinds", strings (List.map Apps.App.Kind.to_string (fst entry.kinds :: snd entry.kinds)));
          ("tags", strings entry.tags);
          ("licence", `String entry.licence);
          ("version", `String (Apps.App.Version.to_string latest.version));
          ("size", `Int latest.size);
          ("installed", Option.fold ~none:`Null ~some:(fun (installed : Installed.t) -> `String (Apps.App.Version.to_string installed.app.version)) installed);
          ("opens", Option.fold ~none:`Null ~some:(fun (installed : Installed.t) -> `String (fst installed.app.entries)) installed);
          ( "update",
            match installed with
            | Some installed when compare (ordered latest.version) (ordered installed.app.version) > 0 -> `String (Apps.App.Version.to_string latest.version)
            | Some _ | None -> `Null );
        ])
      (Option.fold ~none:Lwt.return_none ~some:(pictured source) entry.icon)
  in
  let search arguments =
    Lwt.bind (catalog t)
      (function
        | Error (`Sources error) -> Lwt.return_error (failed "sources_unread" (Sources.explained error))
        | Ok (catalog : Catalog.t) ->
            Lwt.map
              (fun apps ->
                Ok
                  (`Assoc
                     [
                       ( "stores",
                         `List
                           (List.map
                              (fun (listed : Catalog.listed) -> `Assoc [ ("name", `String listed.source.name); ("title", `String listed.index.store); ("apps", `Int (List.length listed.index.entries)) ])
                              catalog.listed) );
                       ("pinned", `Bool (match catalog.policy with Pinned _ -> true | Open _ -> false));
                       ("unread", `List (List.map (fun (store, why) -> `Assoc [ ("store", `String store); ("why", `String why) ]) catalog.unread));
                       ("apps", `List apps);
                     ]))
              (Lwt_list.map_p
                 (fun (source, entry) -> Lwt.map (fun fields -> `Assoc fields) (entry_json source entry))
                 (Catalog.search catalog ~words:(Option.value ~default:"" (text arguments "words"))
                    ~kind:(Option.bind (text arguments "kind") Apps.App.Kind.of_string))))
  in
  let page arguments =
    match text arguments "name" with
    | None -> Lwt.return_error (failed "no_name" "Name the app, such as snake.")
    | Some name ->
        Lwt.bind (catalog t) (function
          | Error (`Sources error) -> Lwt.return_error (failed "sources_unread" (Sources.explained error))
          | Ok catalog -> (
              match Catalog.entry catalog name with
              | None -> Lwt.return_error (failed "not_listed" ("No store in your settings lists " ^ name ^ "."))
              | Some (source, entry) ->
                  Lwt.map
                    (fun ((shots, fields), package) ->
                      let verdict =
                        Result.fold
                          ~error:(fun _ -> `Assoc [ ("seal", `String "unsigned"); ("said", `String "The package could not be fetched from its store.") ])
                          ~ok:(fun package ->
                            let verdict = Verdict.of_package (Catalog.authors ~config:t.config catalog) ~listed:(Some (Index.latest entry).hash) package in
                            match (verdict, Verdict.to_json verdict) with
                            | Mismatch _, _ -> `Assoc [ ("seal", `String "refused"); ("said", `String (Verdict.said verdict)) ]
                            | (Verified _ | Unknown_author _ | Unsigned), `Assoc fields -> `Assoc (fields @ [ ("said", `String (Verdict.said verdict)) ])
                            | (Verified _ | Unknown_author _ | Unsigned), other -> other)
                          package
                      in
                      let installed = Installed.find ~config:t.config entry.name in
                      Ok
                        (`Assoc
                           (fields
                           @ [
                               ("server", Option.fold ~none:`Null ~some:(fun (server : Apps.App.Server.t) -> `String (server.package ^ " " ^ Apps.App.Version.to_string server.version)) (Option.bind (Result.to_option package) (fun package -> (Package.app package).server)));
                               ("rights", strings entry.rights);
                               ("key", `String (Key.Public.to_string entry.key));
                               ("seal", verdict);
                               ( "releases",
                                 `List
                                   (List.map
                                      (fun (release : Index.release) ->
                                        `Assoc
                                          [
                                            ("version", `String (Apps.App.Version.to_string release.version));
                                            ("size", `Int release.size);
                                            ("hash", `String (Package.Hash.to_string release.hash));
                                          ])
                                      (fst entry.releases :: snd entry.releases)) );
                               ("screenshots", `List (List.filter_map Fun.id shots));
                               ( "data",
                                 Option.fold ~none:`Null
                                   ~some:(fun (installed : Installed.t) -> `Int (Storage.used (Storage.of_app ~config:t.config installed.app.name)))
                                   installed );
                             ])))
                    (Lwt.both (Lwt.both (Lwt_list.map_s (pictured source) entry.screenshots) (entry_json source entry)) (Catalog.package source entry))))
  in
  let installed _ =
    Lwt.map
      (fun catalog ->
        Ok
          (`Assoc
             [
               ( "apps",
                 `List
                   (List.map
                      (fun (installed : Installed.t) ->
                        let newer =
                          Option.bind (Result.to_option catalog) (fun catalog ->
                              Option.bind (Catalog.entry catalog (installed.source ^ "/" ^ Apps.App.Name.to_string installed.app.name)) (fun (_, entry) ->
                                  let latest = Index.latest entry in
                                  match compare (ordered latest.version) (ordered installed.app.version) > 0 with
                                  | true -> Some (`String (Apps.App.Version.to_string latest.version))
                                  | false -> None))
                        in
                        `Assoc
                          [
                            ("name", `String (Apps.App.Name.to_string installed.app.name));
                            ("title", `String installed.app.title);
                            ("opens", `String (fst installed.app.entries));
                            ("version", `String (Apps.App.Version.to_string installed.app.version));
                            ("author", `String installed.app.author);
                            ("kinds", strings (List.map Apps.App.Kind.to_string (fst installed.app.kinds :: snd installed.app.kinds)));
                            ("source", `String installed.source);
                            ("seal", Verdict.to_json installed.verdict);
                            ("granted", `Bool (match installed.grant with Consented _ -> true | Unasked -> false));
                            ("data", `Int (Storage.used (Storage.of_app ~config:t.config installed.app.name)));
                            ("update", Option.value ~default:`Null newer);
                          ])
                      (Installed.all ~config:t.config)) );
             ]))
      (catalog t)
  in
  let install_tool arguments =
    match text arguments "name" with
    | None -> Lwt.return_error (failed "no_name" "Name the app, such as snake.")
    | Some name -> Lwt.map (Result.fold ~ok:(fun said -> Ok (`Assoc [ ("said", `String said) ])) ~error:(fun why -> Error (failed "not_installed" why))) (install t name)
  in
  let update_tool arguments =
    let chosen = text arguments "name" in
    Lwt.map
      (fun results ->
        Ok
          (`Assoc
             [
               ( "apps",
                 `List
                   (List.map
                      (fun (installed, result) ->
                        `Assoc
                          [
                            ("name", Option.fold ~none:`Null ~some:(fun (installed : Installed.t) -> `String (Apps.App.Name.to_string installed.app.name)) installed);
                            ( "result",
                              `String
                                (match result with
                                | `Done said | `Asked said -> said
                                | `Current -> "up to date"
                                | `Failed why -> why) );
                          ])
                      results) );
             ]))
      (updates t (fun (installed : Installed.t) -> Option.fold ~none:true ~some:(String.equal (Apps.App.Name.to_string installed.app.name)) chosen))
  in
  let remove_tool arguments =
    Lwt.return
      (let data = match text arguments "data" with Some "keep" -> Some Installed.Keep_data | Some "delete" -> Some Installed.Delete_data | Some _ | None -> None in
       match (Option.bind (text arguments "name") Apps.App.Name.of_string, data) with
      | None, _ -> Error (failed "no_name" "Name an installed app.")
      | Some _, None -> Error (failed "data_unsaid" "Say what happens to its data: keep or delete.")
      | Some name, Some data -> (
          match Installed.find ~config:t.config name with
          | None -> Error (failed "not_installed" (Apps.App.Name.to_string name ^ " is not installed."))
          | Some installed -> (
              match Installed.remove ~config:t.config installed data with
              | Ok () ->
                  journaled t (Installed.removed installed data);
                  Option.iter
                    (fun (server : Apps.App.Server.t) -> Option.iter (fun hub -> Integration.Hub.withdraw hub (Apps.App.Name.to_string server.name)) t.hub)
                    installed.app.server;
                  Ok (`Assoc [ ("said", `String (installed.app.title ^ " is removed" ^ match data with Keep_data -> "; its data is kept." | Delete_data -> ", with its data.")) ])
              | Error (`Installed error) -> Error (failed "not_removed" (Installed.explained error)))))
  in
  let tool name about access properties required serve =
    {
      Integration.Hub.tool =
        {
          name;
          about;
          access;
          schema =
            `Assoc
              [
                ("type", `String "object");
                ("properties", `Assoc (List.map (fun (key, description) -> (key, `Assoc [ ("type", `String "string"); ("description", `String description) ])) properties));
                ("required", strings required);
              ];
          answer = None;
        };
      serve;
    }
  in
  Integration.Hub.host hub ~name:"store" ~title:"IDE Store" ~category:"TeaIDE"
    ~changed:(fun () -> fst (Lwt.wait ()))
    [
      tool "search" "Searches the stores in the person's settings for apps. Answers {stores, pinned, unread, apps: [{name, title, summary, author, store, kinds, tags, version, installed, update}]}."
        Reads
        [ ("words", "Words the app's name, title, summary or tags hold; empty lists everything."); ("kind", "view, canvas, server, filesystem, agent, layer or game.") ]
        [] search;
      tool "app" "An app's page in its store: everything search gives, with its rights as the consent card lists them, its seal, its releases and screenshots."
        Reads [ ("name", "The app, such as snake, or store/snake.") ] [ "name" ] page;
      tool "installed" "The apps installed for the person, with their seal, data size and any newer version." Reads [] [] installed;
      tool "install"
        "Proposes installing an app from a store. It never installs by itself: the person gets a consent card with the app's rights and seal, and it is installed only when they allow it. Answers {said}."
        Reads [ ("name", "The app, such as snake, or store/snake.") ] [ "name" ] install_tool;
      tool "update"
        "Updates installed apps from their stores: an update whose rights do not grow is done at once, one whose rights grow is proposed on a consent card listing only the new rights."
        Reads [ ("name", "One installed app; none updates them all.") ] [] update_tool;
      tool "remove" "Removes an installed app, keeping or deleting its data." Changes
        [ ("name", "The installed app."); ("data", "keep or delete.") ]
        [ "name"; "data" ] remove_tool;
    ]
