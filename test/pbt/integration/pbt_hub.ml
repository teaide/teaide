open QCheck2

(** How a server named in [.teaide/integrations.json] behaves when the hub starts it. *)
type server =
  | Works
  | Exits of int  (** Prints to stderr and exits with this code before it answers. *)
  | Missing_program
  | Needs_secret  (** Live, and its secret is in neither the environment nor the Keychain. *)

let mcp = Filename.concat (Sys.getcwd ()) "../../../integrations/teaide_mcp.exe"

let () =
  Unix.putenv "TEAIDE_KEYCHAIN" "memory";
  Unix.putenv "TEAIDE_CONFIG" (Pbt.temp_dir "teaide-pbt-hub-config-")

let project entries =
  let dir = Pbt.temp_dir "teaide-pbt-hub-" in
  Sys.mkdir (Filename.concat dir ".teaide") 0o755;
  Yojson.Safe.to_file (List.fold_left Filename.concat dir [ ".teaide"; "integrations.json" ]) (`Assoc [ ("integrations", `List entries) ]);
  Result.iter_error (fun _ -> failwith "trust") (Trust.grant ~project:dir);
  dir

let stdio ?(needs = []) ?(env = []) name ~use command args =
  `Assoc
    [
      ("name", `String name);
      ("title", `String name);
      ("category", `String "Test");
      ("use", `String use);
      (use, `Assoc [ ("transport", `String "stdio"); ("command", `String command); ("args", `List (List.map (fun arg -> `String arg) args)); ("env", `Assoc env) ]);
      ("needs", `List (List.map (fun need -> `String need) needs));
    ]

let entry index server =
  let name = Printf.sprintf "server%d" index in
  match server with
  | Works -> stdio name ~use:"demo" mcp [ "workspace" ]
  | Exits code -> stdio name ~use:"demo" "/bin/sh" [ "-c"; Printf.sprintf "echo no answer from %s >&2; exit %d" name code ]
  | Missing_program -> stdio name ~use:"demo" "teaide-no-such-program" []
  | Needs_secret -> stdio name ~use:"live" ~needs:[ Printf.sprintf "TEAIDE_PBT_UNSET_%d" index ] mcp [ "workspace" ]

let links hub =
  match Integration.Hub.read hub [ "integrations" ] with
  | [ (_, `List entries) ] ->
      List.map
        (fun entry ->
          let open Yojson.Safe.Util in
          (to_string (member "name" entry), member "link" entry))
        entries
  | _ -> []

let modules hub = List.sort compare (List.filter_map (function Device.Hosted hosted -> Some hosted.name | _ -> None) (Integration.Hub.devices hub))

let settled hub ~until =
  let rec wait deadline =
    if until (links hub) || Unix.gettimeofday () > deadline then Lwt.return_unit
    else Lwt.bind (Lwt.pick [ Integration.Hub.changed hub; Lwt_unix.sleep 0.2 ]) (fun () -> wait deadline)
  in
  Lwt_main.run (wait (Unix.gettimeofday () +. 20.))

let tag = function `List (`String name :: _) | `String name -> name | other -> Yojson.Safe.to_string other

let isolation =
  Test.make ~name:"any subset of failing servers leaves exactly the other integrations' modules, and each failure says why" ~count:(Pbt.count 8)
    ~print:(fun servers ->
      String.concat ", "
        (List.map (function Works -> "works" | Exits code -> Printf.sprintf "exits %d" code | Missing_program -> "missing program" | Needs_secret -> "needs a secret") servers))
    Gen.(list_size (int_range 1 4) (oneof [ pure Works; map (fun code -> Exits code) (int_range 1 9); pure Missing_program; pure Needs_secret ]))
    (fun servers ->
      let hub = Integration.Hub.start ~project:(project (List.mapi entry servers)) ~path:[] in
      let named = List.mapi (fun index server -> (Printf.sprintf "server%d" index, server)) servers in
      let stood = Hashtbl.create 4 in
      let stands links =
        List.iter
          (fun (name, server) ->
            let link = List.assoc_opt name links in
            match (server, Option.map tag link) with
            | Works, Some "ready" | Exits _, Some "restarting" | Missing_program, Some "failed" | Needs_secret, Some "needs_secrets" -> Option.iter (Hashtbl.replace stood name) link
            | (Works | Exits _ | Missing_program | Needs_secret), _ -> ())
          named;
        Hashtbl.length stood = List.length named
      in
      settled hub ~until:stands;
      let found = List.map (fun (name, link) -> (name, Option.value ~default:link (Hashtbl.find_opt stood name))) (links hub) in
      let expected = List.sort compare ("Integration" :: List.filter_map (function name, Works -> Some (Integration.Hub.module_name name) | _, (Exits _ | Missing_program | Needs_secret) -> None) named) in
      let said name = Yojson.Safe.to_string (Option.value ~default:`Null (List.assoc_opt name found)) in
      let contains needle text =
        let n = String.length needle in
        let rec at i = i + n <= String.length text && (String.sub text i n = needle || at (i + 1)) in
        at 0
      in
      let why =
        List.for_all
          (fun (name, server) ->
            match server with
            | Works -> true
            | Exits code -> contains (Printf.sprintf "\"code\":%d" code) (said name) && contains ("no answer from " ^ name) (said name)
            | Missing_program -> contains "teaide-no-such-program" (said name)
            | Needs_secret -> contains "TEAIDE_PBT_UNSET_" (said name))
          named
      in
      (stands (links hub) && modules hub = expected && why)
      || Test.fail_reportf "modules %s, expected %s; links %s" (String.concat " " (modules hub)) (String.concat " " expected)
           (Yojson.Safe.to_string (`Assoc found)))

let printable = Gen.(string_size ~gen:(oneof [ char_range 'a' 'z'; char_range 'A' 'Z'; char_range '0' '9'; oneof_list [ '-'; '_'; '.'; '+'; '/' ] ]) (int_range 8 40))

let secrets_stay_with_their_server =
  Test.make ~name:"each server gets its own secrets from the Keychain, over a stale or empty variable, and never another's" ~count:(Pbt.count 6)
    ~print:Print.(pair string string)
    (Gen.pair printable printable)
    (fun (first, second) ->
      let index = Random.bits () in
      let mine = Printf.sprintf "TEAIDE_PBT_MINE_%d" index and theirs = Printf.sprintf "TEAIDE_PBT_THEIRS_%d" index in
      Unix.putenv theirs "";
      let seen file = Printf.sprintf "env > %s; exec %s workspace" file mcp in
      let dir =
        project
          [
            stdio "mine" ~use:"live" ~needs:[ mine ] ~env:[ ("TOKEN", `String ("${" ^ mine ^ "}")) ] "/bin/sh" [ "-c"; seen "mine.env" ];
            stdio "theirs" ~use:"live" ~needs:[ theirs ] "/bin/sh" [ "-c"; seen "theirs.env" ];
          ]
      in
      Lwt_main.run (Lwt.map ignore (Lwt.both (Integration.Keychain.store ("secret:" ^ mine) first) (Integration.Keychain.store ("secret:" ^ theirs) second)));
      let hub = Integration.Hub.start ~project:dir ~path:[] in
      settled hub ~until:(fun links -> List.for_all (fun name -> Option.map tag (List.assoc_opt name links) = Some "ready") [ "mine"; "theirs" ]);
      let lines file = match In_channel.with_open_bin (Filename.concat dir file) In_channel.input_all with text -> String.split_on_char '\n' text | exception Sys_error _ -> [] in
      let has file binding = List.mem binding (lines file) in
      let mentions file variable = List.exists (fun line -> String.starts_with ~prefix:(variable ^ "=") line) (lines file) in
      let ours file = List.filter (fun line -> String.starts_with ~prefix:"TEAIDE_PBT" line || String.starts_with ~prefix:"TOKEN=" line) (lines file) in
      (has "mine.env" ("TOKEN=" ^ first)
      && (not (mentions "mine.env" mine))
      && (not (mentions "mine.env" theirs))
      && has "theirs.env" (theirs ^ "=" ^ second)
      && not (mentions "theirs.env" mine))
      || Test.fail_reportf "mine: %s\ntheirs: %s" (String.concat "|" (ours "mine.env")) (String.concat "|" (ours "theirs.env")))

let restarted =
  Test.make ~name:"a server that ends is started again with backoff; its status says why, its secret blanked" ~count:1 Gen.unit (fun () ->
      let need = Printf.sprintf "TEAIDE_PBT_RESTART_%d" (Random.bits ()) and secret = "s3cret-value-for-the-restart" in
      Lwt_main.run (Lwt.map ignore (Integration.Keychain.store ("secret:" ^ need) secret));
      let dir =
        project
          [
            stdio "flaky" ~use:"live" ~needs:[ need ] "/bin/sh"
              [ "-c"; Printf.sprintf "if [ -f started ]; then exec %s workspace; else touch started; echo \"token $%s was refused\" >&2; exit 4; fi" mcp need ];
            stdio "steady" ~use:"demo" mcp [ "workspace" ];
          ]
      in
      let hub = Integration.Hub.start ~project:dir ~path:[] in
      let first = ref `Null in
      settled hub ~until:(fun links ->
          Option.iter (fun link -> if tag link = "restarting" then first := link) (List.assoc_opt "flaky" links);
          !first <> `Null);
      let report = Yojson.Safe.to_string !first in
      let contains needle text =
        let n = String.length needle in
        let rec at i = i + n <= String.length text && (String.sub text i n = needle || at (i + 1)) in
        at 0
      in
      settled hub ~until:(fun links -> Option.map tag (List.assoc_opt "steady" links) = Some "ready");
      let steady_while_down = List.mem "Steady" (modules hub) && not (List.mem "Flaky" (modules hub)) in
      settled hub ~until:(fun links -> Option.map tag (List.assoc_opt "flaky" links) = Some "ready");
      (contains "\"code\":4" report && contains "[secret] was refused" report && (not (contains secret report)) && steady_while_down
      && List.mem "Flaky" (modules hub))
      || Test.fail_reportf "first %s; now %s" report (String.concat " " (modules hub)))

let silent =
  Test.make ~name:"a call to a server whose output is over fails at once, though its program still runs" ~count:3 ~print:Print.int (Gen.int_range 0 200)
    (fun after ->
      let answered id result = Printf.sprintf {|echo '{"jsonrpc":"2.0","id":%d,"result":%s}'; |} id result in
      let script =
        "read -r _; "
        ^ answered 1 {|{"protocolVersion":"2025-06-18","capabilities":{},"serverInfo":{"name":"s","version":"1"}}|}
        ^ "read -r _; read -r _; "
        ^ answered 2 {|{"tools":[{"name":"look","inputSchema":{}}]}|}
        ^ "exec sleep 40 >&-"
      in
      let open Lwt.Syntax in
      Lwt_main.run
        (let* connected = Integration.Client.connect (Process { command = "/bin/sh"; args = [ "-c"; script ]; env = []; withheld = []; cwd = Filename.get_temp_dir_name (); path = [] }) in
         match connected with
         | Error _ -> Test.fail_report "it did not connect"
         | Ok (client, _) ->
             let* () = Lwt_unix.sleep (0.3 +. (float_of_int after /. 1000.)) in
             let* told =
               Lwt.pick
                 [
                   Lwt.map (function Error (`Client Integration.Client.Closed) -> `Closed | Ok _ | Error _ -> `Other) (Integration.Client.call client "look" (`Assoc []));
                   Lwt.map (fun () -> `Waits) (Lwt_unix.sleep 5.);
                 ]
             in
             let+ () = Integration.Client.close client in
             match told with `Closed -> true | `Waits -> Test.fail_report "the call still waits" | `Other -> Test.fail_report "it says something else"))

let kept =
  Test.make ~name:"a secret kept for an integration starts it live with it" ~count:1 Gen.unit (fun () ->
      let need = Printf.sprintf "TEAIDE_PBT_KEPT_%d" (Random.bits ()) in
      let dir = project [ stdio "kept" ~use:"live" ~needs:[ need ] "/bin/sh" [ "-c"; Printf.sprintf "env > kept.env; exec %s workspace" mcp ] ] in
      let hub = Integration.Hub.start ~project:dir ~path:[] in
      settled hub ~until:(fun links -> Option.map tag (List.assoc_opt "kept" links) = Some "needs_secrets");
      let refused = Lwt_main.run (Integration.Hub.keep_secret hub ~integration:"kept" ~variable:"OTHER" "x") in
      let stored = Lwt_main.run (Integration.Hub.keep_secret hub ~integration:"kept" ~variable:need "kept-value-1234") in
      settled hub ~until:(fun links -> Option.map tag (List.assoc_opt "kept" links) = Some "ready");
      let env = match In_channel.with_open_bin (Filename.concat dir "kept.env") In_channel.input_all with text -> String.split_on_char '\n' text | exception Sys_error _ -> [] in
      (Result.is_error refused && Result.is_ok stored && List.mem (need ^ "=kept-value-1234") env && List.mem "Kept" (modules hub))
      || Test.fail_reportf "stored %b, modules %s" (Result.is_ok stored) (String.concat " " (modules hub)))

let slack_typed =
  Test.make ~name:"the Slack demo's tools have typed answers in its module" ~count:1 Gen.unit (fun () ->
      let hub = Integration.Hub.start ~project:(project [ stdio "slack" ~use:"demo" mcp [ "slack" ] ]) ~path:[] in
      settled hub ~until:(fun links -> Option.map tag (List.assoc_opt "slack" links) = Some "ready");
      List.for_all
        (fun tool ->
          match Integration.Hub.tool hub ~integration:"slack" ~tool with
          | Ok reach -> Option.is_some reach.tool.answer
          | Error _ -> false)
        [ "slack_read_channel"; "slack_read_thread"; "slack_search_channels"; "slack_search_users"; "slack_send_message" ]
      && List.exists (function Device.Hosted hosted -> hosted.name = "Slack" && String.length hosted.source > 0 | _ -> false) (Integration.Hub.devices hub))

let vault =
  Test.make ~name:"a folder vault gives back each account's last secret, keeps each in a file of its own only this user reads, and nothing outside the folder"
    ~count:(Pbt.count 200)
    Gen.(list_size (int_range 1 8) (pair (oneof [ oneof_list [ "secret:GITHUB_TOKEN"; "oauth:https://mcp.linear.app/mcp"; "../x"; "a/b"; "" ]; string_size (int_range 0 12) ]) (string_size (int_range 0 40))))
    (fun writes ->
      let root = Pbt.temp_dir "teaide-pbt-vault-" in
      let folder = Filename.concat root "secrets" in
      let vault = Integration.Vault.Folder folder in
      let stored = List.for_all (fun (account, secret) -> Result.is_ok (Lwt_main.run (Integration.Vault.store vault account secret))) writes in
      let last = List.fold_left (fun kept (account, secret) -> (account, secret) :: List.remove_assoc account kept) [] writes in
      let files = Sys.readdir folder in
      stored
      && List.for_all (fun (account, secret) -> Lwt_main.run (Integration.Vault.find vault account) = Ok (Some secret)) last
      && Array.length files = List.length last
      && Array.for_all (fun name -> (Unix.stat (Filename.concat folder name)).st_perm = 0o600) files
      && (Unix.stat folder).st_perm = 0o700
      && Array.to_list (Sys.readdir root) = [ "secrets" ]
      || Test.fail_reportf "%d files for %d accounts" (Array.length files) (List.length last))

let brought_secret =
  Test.make ~name:"an app's server, local or remote, asks for its secret; one kept lands in that app's folder, not the Keychain, and \
       starts only that server with it" ~count:1 Gen.unit (fun () ->
      let need = Printf.sprintf "TEAIDE_PBT_BROUGHT_%d" (Random.bits ()) in
      let dir = project [] in
      let hub = Integration.Hub.start ~project:dir ~path:[] in
      let app name =
        let folder = Pbt.temp_dir ("teaide-pbt-app-" ^ name) in
        Integration.Hub.bring hub
          {
            name;
            title = name;
            transport = Stdio { command = "/bin/sh"; args = [ "-c"; Printf.sprintf "env > kept.env; exec %s workspace" mcp ]; env = [ (need, [ Integration.Config.Secret need ]) ] };
            needs = [ need ];
            folder;
            keeps = Filename.concat folder "secrets";
          };
        folder
      in
      let mine = app "mine" in
      let theirs = app "theirs" in
      let remote = Pbt.temp_dir "teaide-pbt-app-remote" in
      Integration.Hub.bring hub
        {
          name = "remote";
          title = "remote";
          transport = Http { url = "https://127.0.0.1:9/mcp"; credential = Kept need };
          needs = [ need ];
          folder = remote;
          keeps = Filename.concat remote "secrets";
        };
      settled hub ~until:(fun links -> List.for_all (fun name -> Option.map tag (List.assoc_opt name links) = Some "needs_secrets") [ "mine"; "theirs"; "remote" ]);
      let asked = List.map (fun name -> Option.map tag (List.assoc_opt name (links hub))) [ "mine"; "theirs"; "remote" ] in
      let stored = Lwt_main.run (Integration.Hub.keep_secret hub ~integration:"mine" ~variable:need "brought-value-1234") in
      settled hub ~until:(fun links -> Option.map tag (List.assoc_opt "mine" links) = Some "ready");
      let env = match In_channel.with_open_bin (Filename.concat mine "kept.env") In_channel.input_all with text -> String.split_on_char '\n' text | exception Sys_error _ -> [] in
      let keychain = Lwt_main.run (Integration.Keychain.find ("secret:" ^ need)) in
      let secrets = Lwt_main.run (Integration.Hub.secrets hub) in
      (asked = [ Some "needs_secrets"; Some "needs_secrets"; Some "needs_secrets" ]
      && Result.is_ok stored
      && List.mem (need ^ "=brought-value-1234") env
      && keychain = Ok None
      && Array.length (Sys.readdir (Filename.concat mine "secrets")) = 1
      && (not (Sys.file_exists (Filename.concat theirs "secrets")))
      && Option.map tag (List.assoc_opt "theirs" (links hub)) = Some "needs_secrets"
      && List.mem "brought-value-1234" secrets)
      || Test.fail_reportf "stored %b, env %b, keychain %b" (Result.is_ok stored) (List.mem (need ^ "=brought-value-1234") env) (keychain = Ok None))

let resting =
  Test.make ~name:"a source is read once while nobody watches, again once somebody does, and never twice at a time" ~count:1 Gen.unit (fun () ->
      let hub = Integration.Hub.start ~project:(project []) ~path:[] in
      let reads = ref 0 and running = ref 0 and most = ref 0 in
      let tool =
        Integration.Hub.served
          { Integration.Client.name = "slow"; about = "Slow."; access = Reads; schema = `Assoc [ ("type", `String "object") ]; answer = None }
          ~touches:(Fun.const Integration.Touch.Nothing)
          (fun _ ->
            incr reads;
            incr running;
            most := max !most !running;
            Lwt.map
              (fun () ->
                decr running;
                Ok (`Int !reads))
              (Lwt_unix.sleep 0.2))
      in
      let hosted = Integration.Hub.host hub ~name:"slow" ~title:"Slow" ~category:"Test" ~changed:(fun () -> fst (Lwt.wait ())) [ tool ] in
      let source = "mcp:slow/slow?{}" in
      let waited seconds = Lwt_main.run (Lwt_unix.sleep seconds) in
      Integration.Hub.attend hub Unwatched;
      ignore (Integration.Hub.read hub [ source ]);
      waited 7.;
      let alone = !reads in
      Integration.Hub.attend hub Watched;
      waited 0.1;
      Integration.Hub.attend hub Unwatched;
      Integration.Hub.attend hub Watched;
      waited 7.;
      (Result.is_ok hosted && alone = 1 && !reads >= 2 && !most = 1)
      || Test.fail_reportf "alone %d, then %d, at most %d at a time" alone !reads !most)

let unasked =
  Test.make ~name:"no tool of TeaIDE's own servers is called when the server starts" ~count:1 Gen.unit (fun () ->
      let own = [ "workspace"; "git"; "lsp"; "terminal"; "tests"; "ocaml"; "http"; "debug"; "telemetry" ] in
      let dir = project (List.map (fun name -> stdio name ~use:"demo" "/bin/sh" [ "-c"; Printf.sprintf "tee calls.%s | exec %s %s" name mcp name ]) own) in
      let hub = Integration.Hub.start ~project:dir ~path:[] in
      settled hub ~until:(fun links -> List.for_all (fun name -> Option.map tag (List.assoc_opt name links) = Some "ready") own);
      let contains needle text =
        let n = String.length needle in
        let rec at i = i + n <= String.length text && (String.sub text i n = needle || at (i + 1)) in
        at 0
      in
      List.for_all
        (fun name ->
          let sent = In_channel.with_open_bin (Filename.concat dir ("calls." ^ name)) In_channel.input_all in
          (contains "tools/list" sent && not (contains "tools/call" sent)) || Test.fail_reportf "%s was sent %s" name sent)
        own)

let held =
  Test.make ~name:"before the folder is trusted a server switched on says it is held, one switched off that it is not connected" ~count:20
    Gen.(list_size (int_range 1 5) (oneof_list [ "off"; "demo" ]))
    (fun uses ->
      let dir = Pbt.temp_dir "teaide-pbt-held-" in
      Sys.mkdir (Filename.concat dir ".teaide") 0o755;
      let servers = List.mapi (fun at use -> (Printf.sprintf "server%d" at, use)) uses in
      Yojson.Safe.to_file
        (List.fold_left Filename.concat dir [ ".teaide"; "integrations.json" ])
        (`Assoc [ ("integrations", `List (List.map (fun (name, use) -> stdio name ~use "/usr/bin/false" []) servers)) ]);
      let hub = Integration.Hub.start ~project:dir ~path:[] in
      List.for_all
        (fun (name, use) ->
          match
            ( use,
              Lwt_main.run (Integration.Hub.call hub ~integration:name ~tool:"any" (`Assoc [])),
              Integration.Hub.absent hub ~module_name:(Integration.Hub.module_name name) )
          with
          | "off", Error (`Hub (Integration.Hub.Unavailable _)), Some (Switched_off _) | "demo", Error (`Hub (Integration.Hub.Untrusted _)), Some (Held _) -> true
          | _, _, _ -> false)
        servers)

let () = Pbt.run [ held; resting; unasked; isolation; secrets_stay_with_their_server; restarted; silent; kept; slack_typed; vault; brought_secret ]
