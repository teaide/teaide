open QCheck2

let root = Filename.concat (Sys.getcwd ()) "../../../examples"
let read path = In_channel.with_open_bin path In_channel.input_all

let scratch =
  let counter = ref 0 in
  fun label ->
    incr counter;
    let path = Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "teaide-store-%d-%d-%s" (Unix.getpid ()) !counter label) in
    Unix.mkdir path 0o755;
    path

let rec folders path = match Sys.file_exists path with true -> () | false -> folders (Filename.dirname path); Unix.mkdir path 0o755

let write folder (path, contents, mode) =
  let full = List.fold_left Filename.concat folder (String.split_on_char '/' path) in
  folders (Filename.dirname full);
  Out_channel.with_open_bin full (fun channel -> output_string channel contents);
  Unix.chmod full mode

let manifest = read (Filename.concat root "apps/game/app.json")

let tree =
  Gen.(
    map
      (fun files -> List.sort_uniq (fun (a, _, _) (b, _, _) -> String.compare a b) (("app.json", manifest, 0o644) :: files))
      (list_size (int_range 0 6)
         (triple
            (map2 (fun folder name -> folder ^ name) (oneof_list [ ""; "src/"; "assets/"; "tests/"; "a/b/" ]) (oneof_list [ "A.elm"; "b.txt"; "c.json"; "shot.png"; "x" ]))
            (string_size ~gen:char (int_range 0 1200))
            (oneof_list [ 0o644; 0o600; 0o755; 0o700 ]))))

let packed files =
  let folder = scratch "tree" in
  List.iter (write folder) files;
  match Store.Package.pack folder with Ok package -> package | Error (`Package error) -> failwith (Store.Package.explained error)

let secret = Store.Key.Secret.generate ()
let vouched = Store.Authors.bound Store.Authors.empty ~handle:"teaide" (Store.Key.Secret.public secret)

let flipped bytes at by =
  let copy = Bytes.of_string bytes in
  Bytes.set copy at (Char.chr ((Char.code (Bytes.get copy at) + by) mod 256));
  Bytes.to_string copy

let verified bytes =
  match Store.Package.of_bytes bytes with
  | Error _ -> `Refused
  | Ok package -> ( match Store.Verdict.of_package vouched ~listed:None package with Verified _ -> `Verified | Unknown_author _ | Unsigned | Mismatch _ -> `Refused)

let index_of packages =
  List.fold_left
    (fun index package ->
      let app = Store.Package.app package in
      match
        Store.Index.published secret ~store:"Test store" index package
          ~file:("packages/" ^ Apps.App.Name.to_string app.name ^ ".teaapp")
          ~icon:None ~screenshots:[]
      with
      | Ok index -> Some index
      | Error (`Index error) -> failwith (Store.Index.explained error))
    None packages

let listed name version extra =
  let folder = scratch "listed" in
  List.iter (write folder)
    [
      ( "app.json",
        Printf.sprintf
          {|{ "name": "%s", "title": "%s", "version": "%s", "author": "teaide", "kinds": [ "view" ], "rights": { "modules": {}, "calls": [], "files": "none", "commands": "none", "network": "none" }, "entries": [ "Main" ] }|}
          name (String.capitalize_ascii name) version,
        0o644 );
      ("store.json", {|{ "summary": "A test app.", "licence": "MIT", "tags": [ "test" ] }|}, 0o644);
      ("Main.elm", extra, 0o644);
    ];
  match Store.Package.pack folder with Ok package -> Result.fold ~ok:Fun.id ~error:(fun (`Package error) -> failwith (Store.Package.explained error)) (Store.Package.signed secret package) | Error (`Package error) -> failwith (Store.Package.explained error)

let app_of ((kinds, modules, calls, files, commands, hosts), server) =
  let scheme = match List.exists (fun kind -> kind = Apps.App.Kind.Server || kind = Filesystem) kinds with true -> Apps.App.Scheme_name.of_string "notes" | false -> None in
  let rights =
    Result.get_ok
      (Apps.App.rights ~modules ~calls ~files ~commands
         ~network:(match hosts with [] -> Apps.App.No_network | first :: rest -> Hosts (first, rest))
         ~people:No_people ~devices:No_devices ~account:No_account)
  in
  match
    Apps.App.make ~name:(Option.get (Apps.App.Name.of_string "grower")) ~title:"Grower"
      ~version:(Option.get (Apps.App.Version.of_string "1.0.0"))
      ~author:"teaide" ~kinds:(List.hd kinds, List.tl kinds) ~scheme ~rights ~server:None ~chat:Apps.App.Chat.none ~bar:No_bar ~entries:("Grower", [])
  with
  | Error (`App error) -> failwith (Apps.App.explained error)
  | Ok app -> (
      match server with
      | None -> app
      | Some server -> (
          let declared =
            match server with
            | `Local ((registry, package), version, reach, browser, files, (secrets, uses)) ->
                `Assoc
                  [
                    ("name", `String "probe");
                    (registry, `String package);
                    ("version", `String version);
                    ("args", `List []);
                    ("secrets", `List (List.map (fun secret -> `String secret) secrets));
                    ("uses", `List (List.map (fun path -> `String path) uses));
                    ("network", match reach with `Nowhere -> `String "none" | `Anywhere -> `String "any" | `Only hosts -> `Assoc [ ("hosts", `List (List.map (fun host -> `String host) hosts)) ]);
                    ("browser", `String (match browser with `Browser -> "headless" | `No_browser -> "none"));
                    ("files", `String (match files with `Data -> "data" | `No_files -> "none"));
                  ]
            | `Remote (host, path, sign_in) ->
                `Assoc
                  [
                    ("name", `String "probe");
                    ("url", `String ("https://" ^ host ^ path));
                    ("sign_in", match sign_in with `Oauth -> `String "oauth" | `Anonymous -> `String "none" | `Token variable -> `Assoc [ ("token", `String variable) ]);
                  ]
          in
          match Yojson.Safe.from_string (Apps.App.print app) with
          | `Assoc fields -> Result.fold ~ok:Fun.id ~error:(fun (`App error) -> failwith (Apps.App.explained error)) (Apps.App.parse (Yojson.Safe.to_string (`Assoc (fields @ [ ("server", declared) ]))))
          | _ -> failwith "app.json did not print as an object"))

let rights_gen =
  let subset items = Gen.(map (fun picks -> List.filteri (fun index _ -> List.nth picks index) items) (list_size (return (List.length items)) bool)) in
  let access = Gen.oneof_list [ Handler.Ceiling.Reads; Acts ] in
  Gen.(
    map
      (fun ((kinds, modules, calls), (files, commands, hosts)) ->
        ( (match kinds with [] -> [ Apps.App.Kind.View ] | kinds -> kinds),
          modules,
          calls,
          files,
          commands,
          hosts ))
      (pair
         (triple
            (subset Apps.App.Kind.[ View; Canvas; Server; Filesystem; Game ])
            (map (List.filter_map Fun.id) (flatten_list (List.map (fun name -> map (fun (on, access) -> match on with true -> Some (name, access) | false -> None) (pair bool access)) [ "jira"; "slack"; "listen" ])))
            (subset [ "teaide.open_file"; "slack.send_message" ]))
         (triple
            (oneof_list [ Apps.App.No_files; Files Reads; Files Acts ])
            (oneof_list [ Apps.App.No_commands; Commands ])
            (subset [ "a.example.com"; "b.example.com" ]))))

let atoms ((kinds, modules, calls, files, commands, hosts), server) =
  List.map (fun kind -> `Kind kind) kinds
  @ List.concat_map (fun (name, (access : Handler.Ceiling.access)) -> match access with Reads -> [ `Module (name, `Reads) ] | Acts -> [ `Module (name, `Reads); `Module (name, `Acts) ]) modules
  @ List.map (fun call -> `Call call) calls
  @ (match files with Apps.App.No_files -> [] | Files Reads -> [ `Files `Reads ] | Files Acts -> [ `Files `Reads; `Files `Acts ])
  @ (match commands with Apps.App.No_commands -> [] | Commands -> [ `Commands ])
  @ List.map (fun host -> `Host host) hosts
  @ Option.fold ~none:[]
      ~some:(function
        | `Local (program, _, reach, browser, files, (secrets, uses)) ->
            (`Program program :: (match reach with `Nowhere -> [] | `Anywhere -> [ `Reach_anywhere ] | `Only hosts -> List.map (fun host -> `Reach host) hosts))
            @ List.map (fun secret -> `Secret secret) secrets
            @ List.map (fun path -> `Uses path) uses
            @ (match browser with `Browser -> [ `Browser ] | `No_browser -> [])
            @ (match files with `Data -> [ `Server_files ] | `No_files -> [])
        | `Remote (host, _, sign_in) -> `Remote host :: (match sign_in with `Oauth -> [ `Signs_in host ] | `Token variable -> [ `Secret variable ] | `Anonymous -> []))
      server

let expected before after =
  let gained = List.filter (fun atom -> not (List.mem atom (atoms before))) (atoms after) in
  let anywhere = List.mem `Reach_anywhere (atoms before @ gained) in
  List.sort compare
    (List.filter_map
       (function
         | `Module (name, `Reads) when List.mem (`Module (name, `Acts)) gained -> None
         | `Files `Reads when List.mem (`Files `Acts) gained -> None
         | `Module (name, `Reads) -> Some (Store.Growth.Module (name, Reads))
         | `Module (name, `Acts) -> Some (Module (name, Acts))
         | `Files `Reads -> Some (Files Reads)
         | `Files `Acts -> Some (Files Acts)
         | `Call call -> Some (Call call)
         | `Commands -> Some Commands
         | `Host host -> Some (Host host)
         | `Kind kind -> Some (Kind kind)
         | `Program (registry, package) -> Some (Program (registry, package))
         | `Reach _ when anywhere -> None
         | `Reach host -> Some (Reach host)
         | `Reach_anywhere -> Some Reach_anywhere
         | `Browser -> Some Browser
         | `Server_files -> Some Server_files
         | `Secret variable -> Some (Secret variable)
         | `Uses path -> Some (Uses path)
         | `Remote host -> Some (Remote host)
         | `Signs_in host -> Some (Signs_in host))
       gained)

let () =
  let examples = Filename.concat root "store" in
  let example_key = Result.get_ok (Store.Key.of_file (Filename.concat examples "keys/example.key")) in
  (match Store.Index.read ~trusted:(Store.Key.Secret.public example_key) (read (Filename.concat examples "index.json")) with
  | Error (`Index error) -> failwith ("the example store's index does not read: " ^ Store.Index.explained error)
  | Ok index ->
      let authors = Store.Index.authors index in
      List.iter
        (fun (entry : Store.Index.entry) ->
          let release = Store.Index.latest entry in
          let bytes = read (Filename.concat examples release.file) in
          let package = Result.get_ok (Store.Package.of_bytes bytes) in
          (match Store.Verdict.of_package authors ~listed:(Some release.hash) package with
          | Verified _ -> ()
          | verdict -> failwith (release.file ^ " is not verified: " ^ Store.Verdict.said verdict));
          let source =
            match Apps.App.Name.to_string entry.name with
            | name when Sys.file_exists (Filename.concat examples ("apps/" ^ name)) -> Filename.concat examples ("apps/" ^ name)
            | "agents-at-work" -> Filename.concat root "apps/panel"
            | "plasma" -> Filename.concat root "apps/canvas"
            | "recipes" -> Filename.concat root "apps/server"
            | "scratch-folder" -> Filename.concat root "apps/filesystem"
            | "catch" -> Filename.concat root "apps/game"
            | "eye-break" -> Filename.concat root "apps/eye-break"
            | other -> failwith ("an unknown example " ^ other)
          in
          match Store.Package.pack source with
          | Ok repacked when Result.fold ~error:(fun _ -> false) ~ok:(fun sealed -> String.equal (Store.Package.to_bytes sealed) bytes) (Store.Package.signed example_key repacked) -> ()
          | Ok _ | Error _ -> failwith (release.file ^ " is stale: run examples/store/build.sh"))
        index.entries;
      print_endline (Printf.sprintf "the example store reads, verifies and is fresh: %d apps" (List.length index.entries));
      let replayed =
        List.filter_map
          (fun name ->
            let folder = Filename.concat examples ("apps/" ^ name) in
            let replay = Filename.concat folder "tests/replay.json" in
            match (Sys.file_exists replay, Apps.App.parse (read (Filename.concat folder "app.json"))) with
            | false, _ -> None
            | true, Error (`App error) -> failwith (name ^ ": " ^ Apps.App.explained error)
            | true, Ok app -> (
                let modules = List.map (fun entry -> (entry, read (Filename.concat folder (entry ^ ".elm")))) (fst app.entries :: snd app.entries) in
                match Result.map (fun replay -> Lwt_main.run (Widgets.Replay.run modules replay)) (Widgets.Replay.parse (read replay)) with
                | Ok (Ok ()) -> Some name
                | Ok (Error (`Replay failure)) | Error (`Replay failure) -> failwith (name ^ ": " ^ Widgets.Replay.explained failure)))
          (List.sort compare (Array.to_list (Sys.readdir (Filename.concat examples "apps"))))
      in
      print_endline (Printf.sprintf "the example store's apps with a replay build and replay: %d" (List.length replayed)));
  List.iter
    (fun (words, wanted) ->
      match Store.Asked.read ~listed:[ "snake"; "catch"; "plasma" ] words with
      | found when found = wanted -> ()
      | _ -> failwith (Printf.sprintf "%S is not read as the store words it is" words))
    [
      ("open the store", Some Store.Asked.Open_store);
      ("открой магазин", Some Open_store);
      ("найди игру в сторе", Some (Search { words = ""; kind = Some Game }));
      ("find a game in the store", Some (Search { words = ""; kind = Some Game }));
      ("install snake", Some (Install "snake"));
      ("установи snake", Some (Install "snake"));
      ("обнови приложения", Some Update_all);
      ("update my apps", Some Update_all);
      ("show snake in the store", Some (Show "snake"));
      ("install the dependencies", None);
      ("open README.md", None);
      ("update the docs for the parser", None);
    ];
  print_endline "the store's words read with no model";
  (let map =
     Self.Catalogue.of_live []
       {
         Self.Catalogue.unseen with
         store_apps = [ { name = "snake"; title = "Snake"; summary = "Eat the apples"; holding = Installed { version = "1.0.0"; newer = Some "1.1.0" } }; { name = "catch"; title = "Catch"; summary = "Catch the star"; holding = Listed } ];
       }
   in
   List.iter
     (fun words ->
       match Self.Summoning.resolve map ~within:None Show words with
       | Found { ref = { kind = Store_app; id = "snake" }; _ } -> ()
       | Found _ | Between _ | Unknown -> failwith (Printf.sprintf "%S does not resolve to Snake in the store" words))
     [ "the snake app in the store"; "snake in the store"; "store snake" ];
   List.iter
     (fun (id, messages, state) ->
       match Option.map (fun ref -> Self.Catalogue.find map ref) (Self.Ref.make Store_app id) with
       | Some (Some entry) when entry.can.messages = messages && entry.where.state = state && entry.where.place = Document -> ()
       | Some (Some _) | Some None | None -> failwith (Printf.sprintf "%s in the store has the wrong can or where" id))
     [ ("snake", [ "open"; "update"; "remove" ], Self.Catalogue.Open "installed, 1.0.0"); ("catch", [ "install" ], Closed) ]);
  print_endline "the self map resolves an app in the store";
  let page_words = Gen.(map (fun (first, rest) -> String.make 1 first ^ rest) (pair (char_range 'A' 'Z') (string_size ~gen:(char_range 'a' 'z') (int_range 0 12)))) in
  let page_wire =
    Gen.(
      let row =
        map
          (fun (tone, title, under, right) ->
            `Assoc
              ([ ("tone", `String tone); ("title", `String title) ]
              @ Option.fold ~none:[] ~some:(fun under -> [ ("under", `String under) ]) under
              @ match right with `Pill word -> [ ("pill", `String word) ] | `Note word -> [ ("note", `String word) ] | `Bare -> []))
          (quad (oneof_list [ "green"; "red"; "blue"; "purple"; "gray" ]) page_words (option page_words)
             (oneof [ map (fun word -> `Pill word) page_words; map (fun word -> `Note word) page_words; pure `Bare ]))
      in
      let ask =
        map
          (fun (words, reach) ->
            `Assoc
              (("ask", `String words)
              :: (match reach with `Reads -> [ ("reach", `String "reads") ] | `From from -> [ ("reach", `String "reads"); ("from", `String from) ] | `Writes -> [ ("reach", `String "writes") ])))
          (pair page_words (oneof [ pure `Reads; pure `Writes; map (fun from -> `From from) page_words ]))
      in
      let fact = map (fun (title, says) -> `Assoc [ ("title", `String title); ("says", `String says) ]) (pair page_words page_words) in
      let field = map (fun (secret, label, placeholder) -> `Assoc [ ("secret", `String secret); ("label", `String label); ("placeholder", `String placeholder) ]) (triple page_words page_words page_words) in
      let connect =
        oneof
          [
            map (fun (site, path) -> `Assoc [ ("token", `Assoc [ ("site", `String site); ("link", `String ("https://" ^ site ^ "/" ^ path)); ("placeholder", `String "tok_…") ]) ]) (pair page_words page_words);
            map (fun fields -> `Assoc [ ("fields", `List fields) ]) (list_size (int_range 1 4) field);
            map (fun how -> `Assoc [ ("own", `String how) ]) page_words;
          ]
      in
      map
        (fun ((promise, by, screens, asks), (facts, reach, feeds, joined)) ->
          `Assoc
            ([
               ("promise", `String promise);
               ("by", `String by);
               ("screens", `List (List.map (fun (caption, rows) -> `Assoc [ ("caption", `String caption); ("rows", `List rows) ]) screens));
               ("asks", `List asks);
               ("facts", `List facts);
               ("reach", `List (List.map (fun line -> `String line) reach));
             ]
            @ Option.fold ~none:[] ~some:(fun feeds -> [ ("feeds", `String feeds) ]) feeds
            @ Option.fold ~none:[] ~some:(fun joined -> [ ("connect", joined) ]) joined))
        (pair
           (quad page_words page_words (list_size (int_range 0 2) (pair page_words (list_size (int_range 0 5) row))) (list_size (return 3) ask))
           (quad (list_size (return 3) fact) (list_size (int_range 0 4) page_words) (option page_words) (option connect))))
  in
  Pbt.run
    [
      Test.make ~name:"a Store page reads from store.json's words and writes back the same words" ~count:(Pbt.count 300) page_wire (fun wire ->
          match Store.Page.read wire with
          | Error (`Page why) -> Test.fail_reportf "a good page is refused: %s" why
          | Ok page -> Yojson.Basic.equal (Store.Page.to_json page) (Yojson.Safe.to_basic wire) && Store.Page.read (Store.Page.to_json page :> Yojson.Safe.t) = Ok page);
      Test.make ~name:"a Store page with other than three asks or facts, blank words, a pill and a note on one row, a token link not over https, or two ways to connect is refused"
        ~count:(Pbt.count 300)
        Gen.(pair page_wire (int_range 0 5))
        (fun (wire, broken) ->
          let fields = match wire with `Assoc fields -> fields | _ -> [] in
          let set key value = `Assoc ((key, value) :: List.remove_assoc key fields) in
          let spoiled =
            match broken with
            | 0 -> set "asks" (match List.assoc "asks" fields with `List (first :: _) -> `List [ first ] | other -> other)
            | 1 -> set "facts" (match List.assoc "facts" fields with `List facts -> `List (facts @ facts) | other -> other)
            | 2 -> set "promise" (`String "  ")
            | 3 -> set "screens" (`List [ `Assoc [ ("caption", `String "Shot"); ("rows", `List [ `Assoc [ ("tone", `String "red"); ("title", `String "Row"); ("pill", `String "Failed"); ("note", `String "2 s") ] ]) ] ])
            | 4 -> set "connect" (`Assoc [ ("token", `Assoc [ ("site", `String "example.com"); ("link", `String "http://example.com/new"); ("placeholder", `String "") ]) ])
            | _ -> set "connect" (`Assoc [ ("own", `String "Sign in with its CLI."); ("fields", `List []) ])
          in
          match Store.Page.read spoiled with Error (`Page _) -> true | Ok _ -> Test.fail_reportf "a broken page (%d) reads" broken);
      Test.make ~name:"the bundled store only fills absent settings and never trusts external packages" ~count:24
        Gen.(pair (oneof_list [ "workspace/settings.json"; "org/settings.json"; "org/policy.json" ]) (oneof_list [ `Absent; `Empty ]))
        (fun (path, setting) ->
          let config = scratch "sources" in
          let settings = match setting with `Empty -> `Assoc [ ("store.sources", `List []) ] | `Absent -> `Assoc [] in
          let json = if path = "org/policy.json" then `Assoc [ ("locks", settings) ] else settings in
          write config (path, Yojson.Basic.to_string json, 0o600);
          let catalog = Result.get_ok (Lwt_main.run (Store.Catalog.read ~config)) in
          match setting, catalog.listed with
          | `Empty, [] -> true
          | `Absent, [ { source = { at = Bundled; _ }; index } ] ->
              Store.Authors.keys (Store.Catalog.authors ~config catalog) "teaide" = []
              && List.exists (fun (entry : Store.Index.entry) -> Apps.App.Name.to_string entry.name = "eye-break") index.entries
          | _ -> false);
      Test.make ~name:"a call to remove an app written from its type reads back the same, its data kept or deleted in words" ~count:(Pbt.count 200)
        Gen.(pair (string_size ~gen:(char_range 'a' 'z') (int_range 1 12)) (oneof_list [ ("keep", Store.Installed.Keep_data); ("delete", Delete_data) ]))
        (fun (name, (word, data)) ->
          let asked = { Store.Service.name = Option.get (Derived.Words.of_string name); data } in
          Store.Service.removed_to_json asked = `Assoc [ ("name", `String name); ("data", `String word) ]
          && Store.Service.removed_of_json (Store.Service.removed_to_json asked) = asked);
      Test.make ~name:"packing a folder is deterministic: file order, times, hidden files and read bits do not change its bytes" ~count:(Pbt.count 100)
        Gen.(pair tree (int_range 0 1000))
        (fun (files, seed) ->
          let first = scratch "first" and second = scratch "second" in
          List.iter (write first) files;
          List.iter (write second) (List.rev files);
          write second (".DS_Store", "noise", 0o644);
          write second (".git/config", "noise", 0o644);
          List.iter
            (fun (path, _, mode) ->
              Unix.utimes (List.fold_left Filename.concat second (String.split_on_char '/' path)) (float seed) (float seed);
              Unix.chmod (List.fold_left Filename.concat second (String.split_on_char '/' path)) (match mode land 0o111 with 0 -> 0o600 | _ -> 0o700))
            files;
          match (Store.Package.pack first, Store.Package.pack second) with
          | Ok a, Ok b -> (
              let unpacked = Filename.concat (scratch "unpacked") "app" in
              match Store.Package.unpacked a ~into:unpacked with
              | Error _ -> Test.fail_report "the package did not unpack"
              | Ok () -> (
                  match Store.Package.pack unpacked with
                  | Ok again ->
                      String.equal (Store.Package.to_bytes a) (Store.Package.to_bytes b)
                      && String.equal (Store.Package.to_bytes a) (Store.Package.to_bytes again)
                      && Store.Package.files a = List.map (fun (path, contents, _) -> (path, contents)) files
                      || Test.fail_report "two packings of the same files differ"
                  | Error _ -> Test.fail_report "the unpacked folder does not pack"))
          | Error (`Package error), _ | _, Error (`Package error) -> Test.fail_reportf "a folder did not pack: %s" (Store.Package.explained error));
      Test.make ~name:"a signed package verifies as its author's, and any changed byte makes it refused" ~count:(Pbt.count 300)
        Gen.(triple tree (float_range 0. 1.) (int_range 1 255))
        (fun (files, where, by) ->
          let bytes = Result.fold ~error:(fun (`Package error) -> failwith (Store.Package.explained error)) ~ok:Store.Package.to_bytes (Store.Package.signed secret (packed files)) in
          let at = min (String.length bytes - 1) (int_of_float (where *. float (String.length bytes))) in
          match (verified bytes, verified (flipped bytes at by)) with
          | `Verified, `Refused -> true
          | `Refused, _ -> Test.fail_report "the signed package did not verify"
          | `Verified, `Verified -> Test.fail_reportf "byte %d of %d changed and it still verified" at (String.length bytes));
      Test.make ~name:"a signed index reads with its key only, and any changed byte makes it refused" ~count:(Pbt.count 200)
        Gen.(triple (list_size (int_range 1 3) (pair (oneof_list [ "alpha"; "beta"; "gamma" ]) (string_size (int_range 0 40)))) (float_range 0. 1.) (int_range 1 255))
        (fun (apps, where, by) ->
          let versions = Hashtbl.create 3 in
          let packages =
            List.map
              (fun (name, extra) ->
                let version = 1 + Option.value ~default:0 (Hashtbl.find_opt versions name) in
                Hashtbl.replace versions name version;
                listed name (Printf.sprintf "%d.0.0" version) extra)
              apps
          in
          let text = Store.Index.print (Option.get (index_of packages)) in
          let at = min (String.length text - 1) (int_of_float (where *. float (String.length text))) in
          match
            ( Store.Index.read ~trusted:(Store.Key.Secret.public secret) text,
              Store.Index.read ~trusted:(Store.Key.Secret.public secret) (flipped text at by),
              Store.Index.read ~trusted:(Store.Key.Secret.public example_key) text )
          with
          | Ok index, Error _, Error (`Index Store.Index.Another_key) ->
              List.length index.entries = Hashtbl.length versions || Test.fail_report "the index lost an entry"
          | Error (`Index error), _, _ -> Test.fail_reportf "the index does not read: %s" (Store.Index.explained error)
          | Ok _, Ok _, _ -> Test.fail_reportf "byte %d changed and the index still read" at
          | Ok _, Error _, _ -> Test.fail_report "the index read under another store's key");
      Test.make ~name:"an update asks again exactly when its rights grow, its server's included (a new program, reach, browser, files, \
           secret, sign-in folder, remote host or browser sign-in; a version bump, another path on the same host or hosts within any site \
           are not growth), listing exactly the new rights" ~count:(Pbt.count 1000)
        Gen.(
          let subset items = map (fun picks -> List.filteri (fun index _ -> List.nth picks index) items) (list_size (return (List.length items)) bool) in
          let server =
            option
              (oneof
                 [
                   map
                     (fun ((program, version), (reach, browser, files), named) -> `Local (program, version, reach, browser, files, named))
                     (triple
                        (pair (oneof_list [ ("npm", "@playwright/mcp"); ("pypi", "mcp-server-time") ]) (oneof_list [ "0.0.86"; "0.0.87"; "2026.12.5" ]))
                        (triple
                           (oneof
                              [
                                return `Nowhere;
                                return `Anywhere;
                                map (fun hosts -> `Only (List.sort_uniq compare hosts)) (list_size (int_range 1 2) (oneof_list [ "context7.com"; "api.example.com" ]));
                              ])
                           (oneof_list [ `Browser; `No_browser ])
                           (oneof_list [ `Data; `No_files ]))
                        (pair (subset [ "GITHUB_TOKEN"; "PGPASSWORD" ]) (subset [ "~/.aws"; "~/.kube/config" ])));
                   map
                     (fun (host, path, sign_in) -> `Remote (host, path, sign_in))
                     (triple
                        (oneof_list [ "mcp.linear.app"; "mcp.notion.com" ])
                        (oneof_list [ "/mcp"; "/v2/mcp" ])
                        (oneof_list [ `Oauth; `Anonymous; `Token "GITHUB_TOKEN"; `Token "LINEAR_TOKEN" ]));
                 ])
          in
          pair (pair rights_gen server) (pair rights_gen server))
        (fun (before, after) ->
          let wanted = expected before after in
          match (Store.Growth.between ~before:(app_of before) ~after:(app_of after), wanted) with
          | Kept_or_narrowed, [] -> true
          | Grown (first, rest), _ :: _ when List.sort compare (first :: rest) = wanted ->
              List.length (List.sort_uniq compare (List.map Store.Growth.line (first :: rest))) = List.length wanted
              || Test.fail_report "two new rights read as the same line"
          | Kept_or_narrowed, _ :: _ -> Test.fail_report "rights grew and nothing was asked"
          | Grown (first, rest), _ -> Test.fail_reportf "it asked for %s" (String.concat "; " (List.map Store.Growth.line (first :: rest))));
      Test.make ~name:"an app's storage never reaches another app's data, through .. or a link" ~count:(Pbt.count 300)
        Gen.(
          pair
            (pair (oneof_list [ "snake"; "notes"; "chess" ]) (oneof_list [ "scratch-folder"; "snake-2"; "game" ]))
            (list_size (int_range 1 8)
               (pair
                  (map (String.concat "/") (list_size (int_range 1 4) (oneof_list [ "x"; ".."; "."; ""; "data"; "link"; "notes"; "snake"; "a\\b" ])))
                  (string_size (int_range 0 64)))))
        (fun ((mine, theirs), writes) ->
          let config = scratch "apps" in
          let mine = Store.Storage.of_app ~config (Option.get (Apps.App.Name.of_string mine)) in
          let theirs = Store.Storage.of_app ~config (Option.get (Apps.App.Name.of_string theirs)) in
          folders (Store.Storage.folder mine);
          folders (Store.Storage.folder theirs);
          write (Store.Storage.folder theirs) ("secret", "theirs", 0o644);
          Unix.symlink (Store.Storage.folder theirs) (Filename.concat (Store.Storage.folder mine) "link");
          let inside = Store.Storage.folder mine ^ "/" in
          List.iter
            (fun (path, text) ->
              Option.iter
                (fun path ->
                  (match Store.Storage.located mine path with
                  | Ok place when String.starts_with ~prefix:inside place -> ()
                  | Ok place -> Test.fail_reportf "%s was placed at %s" (Store.Storage.Path.to_string path) place
                  | Error _ -> ());
                  ignore (Store.Storage.written mine Store.Storage.Quota.default path text))
                (Store.Storage.Path.of_string path))
            writes;
          match Store.Storage.files theirs with
          | [ (path, "theirs") ] when Store.Storage.Path.to_string path = "secret" -> true
          | files -> Test.fail_reportf "the other app's data changed: %s" (String.concat ", " (List.map (fun (path, _) -> Store.Storage.Path.to_string path) files)));
      Test.make ~name:"an app's storage holds exactly what was written and not removed since, whatever the names" ~count:(Pbt.count 200)
        ~print:Print.(list (pair string (option string)))
        Gen.(
          list_size (int_range 1 12)
            (pair
               (map (String.concat "/") (list_size (int_range 1 3) (oneof_list [ "a"; "a.new"; "a.new.new"; "b"; "b.old" ])))
               (option ~ratio:0.75 (string_size (int_range 0 20)))))
        (fun steps ->
          let storage = Store.Storage.of_app ~config:(scratch "stored") (Option.get (Apps.App.Name.of_string "notes")) in
          let wanted =
            List.fold_left
              (fun held (name, change) ->
                let path = Option.get (Store.Storage.Path.of_string name) in
                let others = List.remove_assoc name held in
                match change with
                | None -> if Result.is_ok (Store.Storage.removed storage path) then others else held
                | Some text -> if Result.is_ok (Store.Storage.written storage Store.Storage.Quota.default path text) then (name, text) :: others else held)
              [] steps
          in
          let found = List.map (fun (path, text) -> (Store.Storage.Path.to_string path, text)) (Store.Storage.files storage) in
          List.sort compare found = List.sort compare wanted || Test.fail_reportf "it holds %s" (Print.(list (pair string string)) found));
      Test.make ~name:"first screens: the answers the real servers give are read" ~count:1 Gen.unit (fun () ->
          let screen integration answers =
            match Lwt_main.run (Option.get (Store.First.screen ~integration ~call:(fun tool _ -> Lwt.return_ok (List.assoc tool answers)))) with
            | Ok (shown : Store.First.t) -> (shown.count, List.map (fun (row : Store.Page.Row.t) -> (row.title, row.under)) shown.rows)
            | Error (`First error) -> Test.fail_reportf "%s: %s" integration (Store.First.explained error)
          in
          let json = Yojson.Safe.from_string in
          screen "gitlab"
            [
              ("list_projects", json {|{"pageInfo":{"hasNextPage":false},"nodes":[{"fullPath":"team/app","name":"app"}]}|});
              ( "list_merge_requests",
                json {|{"pageInfo":{},"nodes":[{"iid":"12","title":"Fix it","draft":false,"author":{"id":"gid://gitlab/User/1","username":"mira"},"targetBranch":"main"}]}|} );
            ]
          = ("1 open", [ ("Fix it", Some "!12 · mira · main") ])
          && screen "kubernetes" [ ("resources_list", json {|{"items":[{"Name":"web-1","Namespace":"prod","Ready":"0/1","Status":"CrashLoopBackOff","Restarts":"4"}]}|}) ]
             = ("1 not running", [ ("web-1", Some "prod · 0/1 · 4 restarts") ])
          && screen "kubernetes" [ ("resources_list", `String "No resources found") ] = ("0 not running", [])
          && screen "sentry"
               [
                 ("find_organizations", json {|{"organizations":[{"slug":"acme"}]}|});
                 ("search_issues", json {|{"issues":[{"shortId":"APP-1","title":"TypeError","culprit":null,"occurrences":2}]}|});
               ]
             = ("1 open", [ ("TypeError", Some "APP-1 · 2 events") ]));
    ]
