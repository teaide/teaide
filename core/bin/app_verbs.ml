let said text = print_endline text
let refused text = prerr_endline ("teaide: " ^ text)

let store ~config =
  let otherwise = List.fold_left Filename.concat config [ "keys"; "app-signing.key" ] in
  match (Sys.getenv_opt "TEAIDE_KEY_STORE", Sys.file_exists "/usr/bin/security") with
  | Some "file", _ | (None | Some _), false -> Store.Key.File otherwise
  | (None | Some _), true -> Store.Key.Keychain { otherwise }

let secret ~config key =
  match key with
  | Some file -> Lwt.return (Result.map_error (fun (`Key error) -> Store.Key.explained error) (Store.Key.of_file file))
  | None -> Lwt.map (function Ok (secret, _) -> Ok secret | Error (`Key error) -> Error (Store.Key.explained error)) (Store.Key.loaded (store ~config))

let asked question =
  match Unix.isatty Unix.stdin with
  | false -> None
  | true -> (
      print_string (question ^ " ");
      flush stdout;
      match In_channel.input_line stdin with Some answer -> Some (String.lowercase_ascii (String.trim answer)) | None -> None)

let journaled ~config body =
  let folder = Filename.concat config "apps" in
  match Log.open_ ~dir:folder with
  | Ok log -> ignore (Log.append log ~session:(Protocol.Session_id "cli") body)
  | Error (`Log _) -> refused ("could not journal in " ^ folder)

let read_package path =
  match In_channel.with_open_bin path In_channel.input_all with
  | exception Sys_error report -> Error report
  | bytes -> Result.map_error (fun (`Package error) -> Store.Package.explained error) (Store.Package.of_bytes bytes)

let shown (proposal : Store.Proposal.t) =
  let app = Store.Package.app proposal.package in
  said
    (Printf.sprintf "%s %s by %s, from %s (%s)" app.title (Apps.App.Version.to_string app.version) app.author proposal.source
       (Store.Verdict.said proposal.verdict))

let agreed (proposal : Store.Proposal.t) consent question =
  match (consent, proposal.verdict) with
  | Node.Cli.Assume_yes, Store.Verdict.Verified _ -> Ok Store.Proposal.Agreed
  | Assume_yes, (Unknown_author _ | Unsigned | Mismatch _) -> Ok Not_asked
  | Ask_person, _ -> (
      match asked question with
      | Some ("y" | "yes") -> Ok Agreed
      | Some _ -> Error `Declined
      | None -> Error `Not_a_terminal)

let carried ~config proposal answer =
  match Store.Proposal.carried ~config proposal answer with
  | Ok (installed, body) ->
      journaled ~config body;
      said
        (Printf.sprintf "%s %s is installed in %s%s" (Apps.App.Name.to_string installed.app.name) (Apps.App.Version.to_string installed.app.version)
           (Store.Installed.code ~config installed.app.name)
           (match installed.grant with
           | Consented _ -> "; its rights are granted."
           | Unasked -> "; TeaIDE asks you for its rights when it first loads it."));
      Verbs.Done
  | Error (`Installed error) ->
      refused (Store.Installed.explained error);
      Failed

let run ~config ~author (verb : Node.Cli.app) =
  match verb with
  | Pack { folder; out } ->
      Lwt.return
        (match Store.Package.pack folder with
        | Error (`Package error) ->
            refused (Store.Package.explained error);
            Verbs.Failed
        | Ok package ->
            let app = Store.Package.app package in
            let out = Option.value out ~default:(Apps.App.Name.to_string app.name ^ "-" ^ Apps.App.Version.to_string app.version ^ ".teaapp") in
            Out_channel.with_open_bin out (fun channel -> output_string channel (Store.Package.to_bytes package));
            said (Printf.sprintf "%s: %s %s, %d bytes, %s (unsigned: teaide app sign %s)" out app.title (Apps.App.Version.to_string app.version) (Store.Package.size package) (Store.Package.Hash.to_string (Store.Package.hash package)) out);
            Done)
  | Keygen { key } ->
      Lwt.map
        (function
          | Error (`Key error) ->
              refused (Store.Key.explained error);
              Verbs.Failed
          | Ok (secret, kept) -> (
              let public = Store.Key.Secret.public secret in
              said
                (Printf.sprintf "Your signing key is %s, kept %s. Packages you sign name you, %s." (Store.Key.Public.to_string public)
                   (match kept with
                   | Store.Key.In_keychain -> "in the Keychain"
                   | In_file path -> "in " ^ path ^ " (only you can read it)"
                   | Instead_of_keychain { path; reason } -> "in " ^ path ^ " (only you can read it), because " ^ reason)
                   author);
              match Result.bind (Store.Authors.read ~config) (fun authors -> Store.Authors.write ~config (Store.Authors.bound authors ~handle:author public)) with
              | Ok () -> Done
              | Error (`Authors error) ->
                  refused (Store.Authors.explained error);
                  Failed))
        (Store.Key.made (Option.fold ~none:(store ~config) ~some:(fun file -> Store.Key.File file) key))
  | Sign { package; key } ->
      Lwt.map
        (fun secret ->
          match (secret, read_package package) with
          | Error why, _ | _, Error why ->
              refused why;
              Verbs.Failed
          | Ok _, Ok unsigned when key = None && (Store.Package.app unsigned).author <> author ->
              refused (Printf.sprintf "app.json names %s as its author, and you sign as %s; change its author or sign with that author's key (--key)." (Store.Package.app unsigned).author author);
              Refused
          | Ok secret, Ok unsigned -> (
              match Store.Package.signed secret unsigned with
              | Error (`Package error) ->
                  refused (Store.Package.explained error);
                  Failed
              | Ok sealed ->
                  Out_channel.with_open_bin package (fun channel -> output_string channel (Store.Package.to_bytes sealed));
                  said
                    (Printf.sprintf "%s is signed as %s by %s, content %s." package (Store.Package.app sealed).author (Store.Key.Public.to_string (Store.Key.Secret.public secret))
                       (Store.Package.Hash.to_string (Store.Package.hash sealed)));
                  Done))
        (secret ~config key)
  | Install { target; consent } ->
      Lwt.bind (Store.Catalog.read ~config) (function
        | Error (`Sources error) ->
            refused (Store.Sources.explained error);
            Lwt.return Verbs.Failed
        | Ok catalog ->
            Lwt.map
              (function
                | Error (`Proposal error) ->
                    refused (Store.Proposal.explained error);
                    Verbs.Refused
                | Ok proposal -> (
                    shown proposal;
                    said "It asks for:";
                    List.iter (fun line -> said ("  " ^ line)) (Apps.App.lines (Store.Package.app proposal.package));
                    match agreed proposal consent "Install it with these rights? [y/N]" with
                    | Ok answer -> carried ~config proposal answer
                    | Error `Declined ->
                        said "Not installed.";
                        Refused
                    | Error `Not_a_terminal ->
                        refused "this needs your yes: run it in a terminal, or add --yes";
                        Usage))
              (Store.Proposal.install ~config catalog (Store.Proposal.target target)))
  | Update { name; consent } ->
      Lwt.bind (Store.Catalog.read ~config) (function
        | Error (`Sources error) ->
            refused (Store.Sources.explained error);
            Lwt.return Verbs.Failed
        | Ok catalog -> (
            let chosen =
              List.filter
                (fun (installed : Store.Installed.t) -> Option.fold ~none:true ~some:(String.equal (Apps.App.Name.to_string installed.app.name)) name)
                (Store.Installed.all ~config)
            in
            match (chosen, name) with
            | [], Some name ->
                refused (name ^ " is not installed.");
                Lwt.return Verbs.Not_found
            | _ ->
                Lwt.map
                  (List.fold_left (fun ending each -> match (ending, each) with Verbs.Done, ending -> ending | ending, _ -> ending) Verbs.Done)
                  (Lwt_list.map_s
                     (fun installed ->
                       Lwt.map
                         (function
                           | Error (`Proposal (Store.Proposal.Up_to_date name)) ->
                               said (name ^ " is up to date.");
                               Verbs.Done
                           | Error (`Proposal error) ->
                               refused (Store.Proposal.explained error);
                               Refused
                           | Ok (proposal : Store.Proposal.t) -> (
                               shown proposal;
                               match proposal.step with
                               | Narrowed _ | Fresh _ ->
                                   said "Its rights do not grow, so nothing is asked.";
                                   carried ~config proposal Not_asked
                               | Grown { grown = first, rest; _ } -> (
                                   said "This version asks for more:";
                                   List.iter (fun line -> said ("  " ^ line)) (first :: rest);
                                   match agreed proposal consent "Update it with these new rights? [y/N]" with
                                   | Ok answer -> carried ~config proposal answer
                                   | Error `Declined ->
                                       said "Not updated.";
                                       Refused
                                   | Error `Not_a_terminal ->
                                       refused "this needs your yes: run it in a terminal, or add --yes";
                                       Usage)))
                         (Store.Proposal.update ~config catalog installed))
                     chosen)))
  | Remove { name; data } ->
      Lwt.return
        (match Store.Installed.find ~config name with
        | None ->
            refused (Apps.App.Name.to_string name ^ " is not installed.");
            Verbs.Not_found
        | Some installed -> (
            let chosen =
              match data with
              | Keep_data -> Some Store.Installed.Keep_data
              | Delete_data -> Some Delete_data
              | Ask_about_data -> (
                  match asked (Printf.sprintf "Remove %s. Keep its data (%d KiB in %s)? [k]eep / [d]elete" installed.app.title (Store.Storage.used (Store.Storage.of_app ~config name) / 1024) (Store.Storage.folder (Store.Storage.of_app ~config name))) with
                  | Some ("k" | "keep") -> Some Keep_data
                  | Some ("d" | "delete") -> Some Delete_data
                  | Some _ | None -> None)
            in
            match chosen with
            | None ->
                refused "say what happens to its data: --keep-data or --delete-data";
                Usage
            | Some data -> (
                match Store.Installed.remove ~config installed data with
                | Ok () ->
                    journaled ~config (Store.Installed.removed installed data);
                    said (Apps.App.Name.to_string name ^ " is removed" ^ match data with Keep_data -> "; its data is kept." | Delete_data -> ", with its data.");
                    Done
                | Error (`Installed error) ->
                    refused (Store.Installed.explained error);
                    Failed)))
  | Publish { package; store = folder; title; key } ->
      Lwt.map
        (fun secret ->
          let index_path = Filename.concat folder "index.json" in
          match (secret, read_package package) with
          | Error why, _ | _, Error why ->
              refused why;
              Verbs.Failed
          | Ok secret, Ok package -> (
              let app = Store.Package.app package in
              let vouched = Option.fold ~none:Store.Authors.empty ~some:(fun (seal : Store.Package.seal) -> Store.Authors.bound Store.Authors.empty ~handle:seal.author seal.key) (Store.Package.seal package) in
              let existing =
                match Sys.file_exists index_path with
                | false -> Ok None
                | true -> (
                    match In_channel.with_open_bin index_path In_channel.input_all with
                    | exception Sys_error report -> Error report
                    | text -> Result.map Option.some (Result.map_error (fun (`Index error) -> Store.Index.explained error) (Store.Index.read ~trusted:(Store.Key.Secret.public secret) text)))
              in
              match (Store.Verdict.of_package vouched ~listed:None package, existing) with
              | Unsigned, _ ->
                  refused "the package is not signed: teaide app sign it first.";
                  Refused
              | (Mismatch _ | Unknown_author _) as verdict, _ ->
                  refused ("the package's seal is not sound: " ^ Store.Verdict.said verdict);
                  Refused
              | Verified _, Error why ->
                  refused why;
                  Failed
              | Verified _, Ok existing -> (
                  let name = Apps.App.Name.to_string app.name in
                  let file = "packages/" ^ name ^ "-" ^ Apps.App.Version.to_string app.version ^ ".teaapp" in
                  let listing = Result.to_option (Store.Index.listing package) in
                  let placed shot = ("screenshots/" ^ name ^ "/" ^ Filename.basename shot, List.assoc shot (Store.Package.files package)) in
                  let copied = List.map placed (Option.fold ~none:[] ~some:(fun (listing : Store.Index.listing) -> listing.screenshots) listing) in
                  let icon = Option.map placed (Option.bind listing (fun (listing : Store.Index.listing) -> listing.icon)) in
                  let store = Option.value title ~default:(Option.fold ~none:(Filename.basename folder) ~some:(fun (index : Store.Index.t) -> index.store) existing) in
                  match Store.Index.published secret ~store existing package ~file ~icon:(Option.map fst icon) ~screenshots:(List.map fst copied) with
                  | Error (`Index error) ->
                      refused (Store.Index.explained error);
                      Refused
                  | Ok index ->
                      let write relative bytes =
                        let path = List.fold_left Filename.concat folder (String.split_on_char '/' relative) in
                        let rec folders path = match Sys.file_exists path with true -> () | false -> folders (Filename.dirname path); Unix.mkdir path 0o755 in
                        folders (Filename.dirname path);
                        Out_channel.with_open_bin path (fun channel -> output_string channel bytes)
                      in
                      write file (Store.Package.to_bytes package);
                      List.iter (fun (relative, bytes) -> write relative bytes) (Option.to_list icon @ copied);
                      write "index.json" (Store.Index.print index);
                      said
                        (Printf.sprintf "%s %s is published in %s (%s); the index is signed again, head %s." app.title (Apps.App.Version.to_string app.version) folder index.store index.head);
                      Done)))
        (secret ~config key)
  | Listed ->
      List.iter
        (fun (installed : Store.Installed.t) ->
          said
            (Printf.sprintf "%s %s  from %s  %s  %s" (Apps.App.Name.to_string installed.app.name) (Apps.App.Version.to_string installed.app.version) installed.source
               (Store.Verdict.said installed.verdict)
               (match installed.grant with Consented _ -> "rights granted" | Unasked -> "rights not asked yet")))
        (Store.Installed.all ~config);
      Lwt.return Verbs.Done
