let () =
  let project = Filename.temp_dir "teaide-guard" "" in
  Unix.mkdir (Filename.concat project ".teaide") 0o755;
  let question = "Find me a tool that brews coffee" in
  let answer = "I stopped: this question took more calls than one turn allows." in
  let searching words =
    String.concat "\n"
      [
        "```elm";
        "module Main exposing (main)";
        "";
        "import Agent exposing (..)";
        "import Catalog";
        "";
        "";
        "main : Task String String";
        "main =";
        "    Catalog.search \"" ^ words ^ "\" |> mapErr (\\_ -> \"no catalog\")";
        "```";
      ]
  in
  Out_channel.with_open_bin (Filename.concat project "script.json") (fun channel ->
      Out_channel.output_string channel
        (Yojson.Safe.to_string
           (`Assoc
             [
               ( "questions",
                 `List
                   [
                     `Assoc
                       [
                         ("question", `String question);
                         ( "turns",
                           `List
                             (List.map (fun words -> `Assoc [ ("reply", `String (searching words)) ]) [ "coffee"; "brew"; "espresso"; "kettle"; "beans"; "cup"; "mug"; "barista" ]) );
                       ];
                   ] );
             ])));
  Out_channel.with_open_bin (List.fold_left Filename.concat project [ ".teaide"; "model.json" ]) (fun channel ->
      Out_channel.output_string channel {|{ "provider": "replay", "script": "script.json" }|});
  let session = Protocol.Session_id "s" in
  let log = Result.get_ok (Log.open_ ~dir:project) in
  let hub = Integration.Hub.start ~project ~path:[] in
  Result.iter_error
    (fun _ -> print_endline "FAIL  the test integration is not hosted")
    (Integration.Hub.host hub ~name:"pantry" ~title:"Pantry" ~category:"Test" ~changed:(fun () -> fst (Lwt.wait ()))
       [
         Integration.Hub.served
           { name = "shelves"; about = "The pantry's shelves."; access = Reads; schema = `Assoc [ ("type", `String "object") ]; answer = None }
           ~touches:(Fun.const Integration.Touch.Nothing)
           (fun _ -> Lwt.return_ok (`List [ `String "tea" ]));
       ]);
  let skills = Skills.Catalog.roots ~built_in:project ~config:project ~project in
  let core = Servers.Core.started ~widest:(Agents.widest ~project hub) in
  let studio = Studio.create log ~session ~project ~core ~data:project ~shell:(fst (Lwt.wait ())) in
  let agents =
    Agents.create log ~session ~project ~toolchain:(Toolchain.inherited ()) ~hub ~skills ~studio ~core
      ~sight:(fun _ -> Lwt.return_none)
      ~outlines:(fun () -> [])
      ~thoughts:(Widgets.Thoughts.create ()) ~person:project ~arranged:(fst (Lwt.wait ()))
      ~machines:(Machines.Registry.create log ~session ~project:"." ~socket:None (Servers.Core.mounts core))
  in
  let outcome =
    match Agents.ask agents ~where:Core_folder ~thread:None ~recalled:"" ~context:[] question with
    | Error problem -> Error ("not asked: " ^ Yojson.Basic.to_string (Protocol.problem_to_json problem))
    | Ok (_, answered) -> (
        match Lwt_main.run (Lwt.pick [ Lwt.map Option.some answered; Lwt.map (fun () -> None) (Lwt_unix.sleep 90.) ]) with
        | None -> Error "still working after 90 seconds"
        | Some (Error fault) -> Error ("unanswered: " ^ Yojson.Basic.to_string (Protocol.question_fault_to_json fault))
        | Some (Ok { answer = said; _ }) when String.trim said = answer -> Ok ()
        | Some (Ok { answer = said; _ }) -> Error ("answered " ^ said))
  in
  match outcome with
  | Ok () -> print_endline "ok    a model that keeps calling Catalog.search ends its turn in one sentence, not Working forever"
  | Error reason ->
      Printf.printf "FAIL  a model that keeps calling Catalog.search ends its turn in one sentence: %s\n" reason;
      exit 1
