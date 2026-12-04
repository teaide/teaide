let () =
  let holds part text =
    let n = String.length part in
    let rec at i = i + n <= String.length text && (String.sub text i n = part || at (i + 1)) in
    at 0
  in
  let failures =
    List.filter_map
      (fun (example : Widgets.Examples.t) ->
        let failed report = Some (example.folder ^ ": " ^ report) in
        match (Apps.App.parse example.app, Widgets.Replay.parse example.replay) with
        | Error (`App error), _ -> failed (Apps.App.explained error)
        | _, Error (`Replay failure) -> failed (Widgets.Replay.explained failure)
        | Ok app, Ok replay -> (
            let modules = [ (example.module_name, example.source) ] in
            match
              ( Widgets.Manifest.within app.rights Granted [] (List.map snd (Widgets.Host.libraries [ example.source ] @ modules)),
                List.for_all (fun part -> holds (String.trim part) Widgets.Llms.page) [ example.app; example.source; example.replay ],
                fst app.entries = example.module_name )
            with
            | Error (`Manifest ({ imported; _ } : Widgets.Manifest.missing)), _, _ -> failed ("app.json does not grant " ^ imported)
            | _, false, _ -> failed "llms.txt does not hold the example whole"
            | _, _, false -> failed "its first entry is not its module"
            | Ok _, true, true -> (
                match Lwt_main.run (Widgets.Replay.run modules replay) with
                | Ok () -> None
                | Error (`Replay failure) -> failed (Widgets.Replay.explained failure))))
      Widgets.Examples.all
  in
  let within = Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "teaide-new-app-%d" (Unix.getpid ())) in
  let made =
    List.filter_map
      (fun starter ->
        let failed report = Some ("new " ^ Apps.Starter.to_string starter ^ " app: " ^ report) in
        let name = Option.get (Apps.App.Name.of_string ("my-" ^ Apps.Starter.to_string starter)) in
        match Widgets.Scaffold.write { name; starter; author = "someone" } ~within with
        | Error (`Scaffold refusal) -> failed (Widgets.Scaffold.explained refusal)
        | Ok { app; folder } -> (
            let read path = In_channel.with_open_bin (Filename.concat folder path) In_channel.input_all in
            let module_name = Apps.App.Name.module_name name in
            match (Apps.App.parse (read "app.json"), Widgets.Replay.parse (read (Filename.concat "tests" "replay.json"))) with
            | Ok written, Ok replay when written = app && fst app.entries = module_name -> (
                match Lwt_main.run (Widgets.Replay.run [ (module_name, read (module_name ^ ".elm")) ] replay) with
                | Ok () -> None
                | Error (`Replay failure) -> failed (Widgets.Replay.explained failure))
            | Ok _, Ok _ -> failed "its app.json is not the app it made"
            | Error (`App error), _ -> failed (Apps.App.explained error)
            | _, Error (`Replay failure) -> failed (Widgets.Replay.explained failure)))
      Apps.Starter.all
  in
  ignore (Sys.command ("rm -rf " ^ Filename.quote within));
  let failures = failures @ made in
  List.iter prerr_endline failures;
  Printf.printf "%d examples and %d new apps built and replayed, %d failed\n" (List.length Widgets.Examples.all) (List.length Apps.Starter.all) (List.length failures);
  if failures <> [] then exit 1
