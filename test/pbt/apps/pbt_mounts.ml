open QCheck2

let () =
  let project = Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "teaide-mounts-%d" (Unix.getpid ())) in
  (match Sys.mkdir project 0o755 with () -> () | exception Sys_error _ -> ());
  let example = List.find (fun (example : Widgets.Examples.t) -> example.kind = Apps.App.Kind.Filesystem) Widgets.Examples.all in
  let global = { Value.module_name = example.module_name; name = "server" } in
  let modules = [ (example.module_name, example.source) ] in
  let compiled =
    match Lang.compile_modules (Lang.Calls.plugging [] Lang.Calls.pure) (Widgets.Host.libraries (List.map snd modules) @ modules) ~entries:[ global ] with
    | Ok compiled -> compiled
    | Error report -> failwith ("the filesystem example's server does not build:\n" ^ report)
  in
  let names = [| "hello.txt"; "notes/todo.txt"; "plan.txt"; "notes/deep/idea.txt" |] in
  Pbt.run
    [
      Test.make ~name:"a call after a file of a guest's mount was read or searched is steered by it; files of the project and of the core's own mounts steer nothing"
        ~count:(Pbt.count 200)
        ~print:(fun sources -> String.concat ", " (List.map (fun (_, path, _) -> path) sources))
        Gen.(
          list_size (int_range 0 4)
            (map2
               (fun (root, trust) found ->
                 match found with `Read -> (Value.File (root ^ "a.md"), root ^ "a.md", trust) | `Found -> (Value.Search (root ^ "*.md"), root ^ "*.md", trust))
               (oneof_list [ ("", `Ours); ("docs/", `Ours); ("/ui/", `Ours); ("/box/", `Outside) ])
               (oneof_list [ `Read; `Found ])))
        (fun sources ->
          let project = Filename.get_temp_dir_name () in
          let core = Servers.Core.started ~widest:(fun mounts -> Servers.Mounts.granted mounts ~project ~apis:[] ~untrusted:[]) in
          let mounts = Servers.Core.mounts core in
          let answering ~caller:_ _ = Lwt.return Scheme.Unsupported in
          Servers.Mounts.kept mounts ~name:"ui" answering;
          Servers.Mounts.mounted mounts ~name:"box" ~handle:"box" Reads ~heard:ignore (Answering answering);
          let os = Servers.Mounts.granted mounts ~project ~apis:[] ~untrusted:[] in
          let call = Protocol.Integration_call { integration = "terminal"; tool = "runCommand"; arguments = `Assoc [] } in
          let expected = List.sort_uniq String.compare (List.filter_map (fun (_, path, trust) -> match trust with `Outside -> Some path | `Ours -> None) sources) in
          let named =
            match Consent.steering ~untrusted:(Servers.Mounts.outside mounts os) (List.map (fun (source, _, _) -> source) sources) call with
            | Plain _ -> []
            | Steered { by = first, rest; _ } -> first :: rest
          in
          named = expected || Test.fail_reportf "steered by %s" (String.concat ", " named));
      Test.make
        ~name:
          "an agent's writes to an app's mounted folder are staged: the app's server sees no write before the person \
           approves the diff, all of them after, and none when the diff is returned"
        ~count:(Pbt.count 40)
        ~print:(fun (writes, approved) ->
          Printf.sprintf "%s; %s"
            (String.concat "; " (List.map (fun (index, text) -> names.(index mod Array.length names) ^ " := " ^ text) writes))
            (match approved with `Approved -> "approved" | `Returned -> "returned"))
        Gen.(
          pair
            (list_size (int_range 1 6) (pair nat_small (string_size ~gen:(char_range 'a' 'e') (int_range 1 6))))
            (oneof_list [ `Approved; `Returned ]))
        (fun (writes, approved) ->
          let job = Job.root ~clock:(fun _ -> fst (Lwt.wait ())) ~journal:Job.Journal.unkept (Os.granted project ~net:[]) Job.Quota.unlimited in
          let served = Result.get_ok (Server.Program.started (Interp.load ~budget:(Each 1_000_000) compiled) global job) in
          let reached = ref [] in
          let core = Servers.Core.started ~widest:(fun mounts -> Servers.Mounts.granted mounts ~project ~apis:[] ~untrusted:[]) in
          let mounts = Servers.Core.mounts core in
          Servers.Mounts.mounted mounts ~name:"scratch" ~handle:"scratch" Writes ~heard:ignore
            (Answering
               (fun ~caller:_ (request : Scheme.request) ->
                 (match request with
                 | Write { path; _ } | Remove path -> reached := path :: !reached
                 | Commit written -> reached := List.map (fun ({ path; _ } : Scheme.written) -> path) written @ !reached
                 | List _ | Read _ | Search _ | Stat _ | Run _ -> ());
                 Server.Program.answered served request));
          let os = Servers.Mounts.granted mounts ~project ~apis:[] ~untrusted:[] in
          let source =
            String.concat "\n"
              ([ "module Main exposing (main)"; ""; "import Agent exposing (..)"; ""; ""; "main : Task IoErr ()"; "main ="; "    succeed ()" ]
              @ List.map
                  (fun (index, text) -> Printf.sprintf "        |> andThen (\\_ -> writeIn scratch %S %S)" names.(index mod Array.length names) text)
                  writes)
            ^ "\n"
          in
          let read name = Lwt_main.run (Servers.Mounts.answered mounts ~name:"scratch" ~caller:Unnamed (Read name)) in
          let seeded = Array.map read names in
          match
            Result.map
              (fun run ->
                Lwt_main.run
                  (Run.run run ~fuel:Run.unmetered ~space:(Os.view os).space ~seen:[] (Handler.staged (Os.workspace os) Handler.Disabled)
                     ~settle:(fun _ -> Lwt.return (Ok ()))))
              (Run.compiled (Os.table os) source)
          with
          | Error report -> Test.fail_reportf "the program did not compile: %s" report
          | Ok (Error _) -> Test.fail_reportf "the program did not run"
          | Ok (Ok (outcome, overlay)) -> (
              let staged = Handler.Overlay.changes overlay in
              let before = !reached in
              let last name = List.fold_left (fun found (index, text) -> if names.(index mod Array.length names) = name then Some text else found) None writes in
              match (outcome, before) with
              | Run.Finished (Ok _), [] -> (
                  match approved with
                  | `Returned ->
                      let kept = !reached = [] && Array.for_all2 (fun name seed -> read name = seed) names seeded in
                      Job.kill job "done";
                      kept || Test.fail_reportf "a returned diff reached the server: %s" (String.concat ", " !reached)
                  | `Approved -> (
                      match Lwt_main.run (Tools.commit (Os.workspace os) staged) with
                      | Error _ -> Test.fail_reportf "the approved diff did not commit"
                      | Ok () ->
                          let kept =
                            Array.for_all2
                              (fun name seed ->
                                match (last name, read name) with
                                | Some text, Contents { text = now; _ } -> String.equal text now
                                | None, now -> now = seed
                                | Some _, _ -> false)
                              names seeded
                          in
                          Job.kill job "done";
                          kept || Test.fail_reportf "after approval the server does not hold what the agent wrote"))
              | Run.Finished (Ok _), reached -> Test.fail_reportf "the server saw %s before the diff was approved" (String.concat ", " reached)
              | (Run.Finished (Error _) | Reached _ | Unfillable _), _ -> Test.fail_reportf "the program did not finish"));
    ]
