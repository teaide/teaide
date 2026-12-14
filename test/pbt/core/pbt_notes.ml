open QCheck2

let session = Protocol.Session_id "s"

let rec until ~seconds probe =
  Option.fold ~some:Lwt.return_some
    ~none:(match seconds > 0. with true -> Lwt.bind (Lwt_unix.sleep 0.05) (fun () -> until ~seconds:(seconds -. 0.05) probe) | false -> Lwt.return_none)
    (probe ())

let agents_in dir seen =
  let log = Result.get_ok (Log.open_ ~dir) in
  let hub = Integration.Hub.start ~project:dir ~path:[] in
  let skills = Skills.Catalog.roots ~built_in:dir ~config:dir ~project:dir in
  let core = Servers.Core.started ~widest:(Agents.widest ~project:dir hub) in
  let studio = Studio.create log ~session ~project:dir ~core ~data:dir ~shell:(fst (Lwt.wait ())) in
  let layouts = Layout.Store.open_ log ~session ~owner:(Person_id "owner") ~dir in
  ( log,
    Servers.Core.mounts core,
    Agents.create log ~session ~project:dir ~toolchain:(Toolchain.inherited ()) ~hub ~skills ~studio ~core ~sight:(fun _ -> Lwt.return_none)
      ~outlines:(fun () -> []) ~thoughts:(Widgets.Thoughts.create ()) ~person:dir
      ~arranged:(Lwt.return { Agents.layouts; person = Person_id "owner"; first = "Agents"; seen = (fun () -> seen) })
      ~machines:(Machines.Registry.create log ~session ~project:"." ~socket:None (Servers.Core.mounts core)) )

let () =
  let kinds = Self.Ref.[ View; Layout; Pack; Integration; File; Machine; Command ] in
  Pbt.run
    [
      Test.make
        ~name:
          "a search a mount cuts short and a build's output git ignores reach the agent's step line and its notes, and \
           the command's output stays its own"
        ~count:(Pbt.count 2)
        ~print:(fun (why, matches, built) -> Printf.sprintf "cut because %S after %d matches; built %s" why matches built)
        Gen.(
          triple
            (map2 (fun reason count -> Printf.sprintf "%s %d" reason count) (oneof_list [ "it stopped after"; "it stopped at"; "files over 1 MiB were skipped:" ]) (int_range 1 99))
            (int_range 0 3) (oneof_list [ "app.exe"; "out.o"; "cli.bin" ]))
        (fun (why, matches, built) ->
          let dir = Filename.temp_dir "teaide-pbt-notes" "" in
          let program body = String.concat "\n" ([ "Looking."; ""; "```elm"; "module Main exposing (main)"; ""; "import Agent exposing (..)"; ""; ""; "main : Task String String"; "main =" ] @ body @ [ "```" ]) in
          let turn reply = `Assoc [ ("reply", `String reply); ("input", `Int 50); ("output", `Int 10) ] in
          Unix.mkdir (Filename.concat dir ".teaide") 0o755;
          Out_channel.with_open_bin (List.fold_left Filename.concat dir [ ".teaide"; "model.json" ]) (fun channel ->
              Out_channel.output_string channel {|{"provider": "replay", "script": "replay.json"}|});
          Out_channel.with_open_bin (Filename.concat dir ".gitignore") (fun channel -> Out_channel.output_string channel "build/\n.teaide/\nreplay.json\n");
          Yojson.Safe.to_file (Filename.concat dir "replay.json")
            (`Assoc
              [
                ( "goals",
                  `List
                    [
                      `Assoc
                        [
                          ("goal", `String "look through the big mount");
                          ( "planner",
                            `List
                              [
                                turn
                                  (program
                                     [
                                       "    grepIn big { pattern = \"needle\", glob = \"**\" }";
                                       "        |> map (\\found -> String.fromInt (List.length found))";
                                       "        |> onError (\\_ -> succeed \"offline\")";
                                     ]);
                                turn (Yojson.Safe.to_string (`Assoc [ ("target", `String "project"); ("tasks", `List [ `Assoc [ ("title", `String "Build"); ("brief", `String "Build the app here.") ] ]) ]));
                              ] );
                          ( "parts",
                            `List
                              [
                                `Assoc
                                  [
                                    ("part", `String "build the app");
                                    ("turns", `List [ turn (program [ Printf.sprintf "    shell \"mkdir -p build && printf x > build/%s && echo made\"" built; "        |> map .out" ]); turn "Built." ]);
                                  ];
                              ] );
                        ];
                    ] );
              ]);
          List.iter
            (fun arguments ->
              match Unix.system (Filename.quote_command "git" ("-C" :: dir :: arguments) ^ " >/dev/null 2>&1") with
              | Unix.WEXITED 0 -> ()
              | _ -> failwith ("git " ^ String.concat " " arguments))
            [ [ "init"; "-q" ]; [ "add"; ".gitignore" ]; [ "-c"; "user.name=t"; "-c"; "user.email=t@t"; "commit"; "-q"; "-m"; "start" ] ];
          Unix.putenv "TEAIDE_CONFIG" (Filename.concat dir "config");
          Result.get_ok (Trust.grant ~project:dir);
          let log, mounts, agents = agents_in dir Self.Catalogue.unseen in
          let found = List.init matches (fun line -> { Scheme.path = "src/a.ml"; line = line + 1; text = "needle" }) in
          Servers.Mounts.mounted mounts ~name:"big" ~handle:"big" Reads ~heard:ignore
            (Answering
               (fun ~caller:_ (request : Scheme.request) ->
                 Lwt.return
                   (match request with
                   | Search _ -> Scheme.Cut { found; why }
                   | List _ -> Listing []
                   | Read path | Stat path -> Missing path
                   | Write _ | Remove _ | Commit _ | Run _ -> Refused "read-only")));
          let ignored = "Not kept, because git ignores them: build/" ^ built in
          let stepped said = List.exists (fun (event : Protocol.event) -> match event.body with Agent_step { description; _ } -> said description | _ -> false) (Log.since log 0) in
          let contains text piece =
            let n = String.length piece in
            let rec at i = i + n <= String.length text && (String.sub text i n = piece || at (i + 1)) in
            at 0
          in
          let cut description = contains description "stopped before the end" && contains description why in
          match Agents.start agents ~where:Core_folder ~context:[] ~by:None "Look through the big mount" with
          | Error problem -> Test.fail_reportf "refused: %s" (Yojson.Basic.to_string (Protocol.problem_to_json problem))
          | Ok _ -> (
              match Lwt_main.run (until ~seconds:60. (fun () -> match stepped cut && stepped (String.equal ignored) with true -> Some () | false -> None)) with
              | None ->
                  Test.fail_reportf "the step lines were %s"
                    (String.concat " | " (List.filter_map (fun (event : Protocol.event) -> match event.body with Agent_step { description; _ } -> Some description | _ -> None) (Log.since log 0)))
              | Some () ->
                  let notes = List.concat_map (fun (event : Protocol.event) -> match event.body with Agent_noted { notes; _ } -> notes | _ -> []) (Log.since log 0) in
                  let journals =
                    let folder = List.fold_left Filename.concat dir [ ".teaide"; "log" ] in
                    String.concat "\n"
                      (List.concat_map
                         (fun sub ->
                           match Sys.readdir (Filename.concat folder sub) with
                           | exception Sys_error _ -> []
                           | files -> List.map (fun file -> In_channel.with_open_bin (List.fold_left Filename.concat folder [ sub; file ]) In_channel.input_all) (Array.to_list files))
                         [ "agents"; "goals" ])
                  in
                  (List.exists (function Protocol.Note_cut { why = noted; _ } -> String.equal noted why | _ -> false) notes || Test.fail_report "no cut note was journaled")
                  && (List.mem (Protocol.Note_ignored { path = "build/" ^ built }) notes || Test.fail_report "no not-kept note was journaled")
                  && (not (contains journals "teagent: not kept") || Test.fail_report "a command's output still carries the not-kept line")
                  && (contains journals "made" || Test.fail_report "the command's own output was not journaled")));
      Test.make ~name:"/ui read by an agent never lists a kind the person's layer hides from agents, and read by the person lists it"
        ~count:(Pbt.count 30)
        ~print:(fun allowed -> String.concat "," (List.map Self.Ref.word allowed))
        Gen.(map (fun picks -> List.filteri (fun at _ -> List.nth picks at) kinds) (list_size (return (List.length kinds)) bool))
        (fun allowed ->
          let dir = Filename.temp_dir "teaide-pbt-ui" "" in
          let seen =
            {
              Self.Catalogue.unseen with
              views = [ { id = "files"; title = "Files"; drawn_by = None } ];
              commands = [ { id = "clear"; title = "Clear"; takes = None } ];
              layouts = [ "Code" ];
              packs = [ "ide" ];
              integrations = [ { name = "slack"; title = "Slack" } ];
              files = [ "README.md"; "src/main.ml" ];
              machines = [ { alias = "local"; reach = Here } ];
              custom = { Self.Catalogue.no_custom with agents = Only_kinds allowed };
            }
          in
          let _, mounts, agents = agents_in dir seen in
          match Agents.host agents with
          | Error _ -> Test.fail_report "the core's integrations were not hosted"
          | Ok () -> (
              let listed caller path =
                match Lwt_main.run (Servers.Mounts.answered mounts ~name:"ui" ~caller path) with
                | Listing entries -> List.map (fun (entry : Scheme.entry) -> entry.name) entries
                | _ -> []
              in
              let agent = listed (Named "a1") (List "") and person = listed (Named "person") (List "") in
              let hidden = List.filter (fun kind -> not (List.mem kind allowed)) kinds in
              match
                ( List.filter (fun word -> not (List.exists (fun kind -> Self.Ref.word kind = word) allowed)) agent,
                  List.filter (fun kind -> not (List.mem (Self.Ref.word kind) person)) kinds,
                  List.filter (fun kind -> listed (Named "a1") (List (Self.Ref.word kind)) <> []) hidden )
              with
              | [], [], [] -> true
              | shown, _, _ :: _ | (_ :: _ as shown), _, _ -> Test.fail_reportf "an agent's /ui shows %s, and its layer hides them" (String.concat ", " shown)
              | [], missing, [] -> Test.fail_reportf "the person's /ui lacks %s" (String.concat ", " (List.map Self.Ref.word missing))));
    ]
