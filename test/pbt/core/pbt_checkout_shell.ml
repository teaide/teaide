open QCheck2

(** One line of a script, by what it does to the checkout. *)
type step =
  | Rewrites of string
  | Removes of string
  | Creates of string
  | Builds  (** Writes a file git ignores. *)

let sh dir line = ignore (Sys.command (Filename.quote_command "/bin/sh" [ "-c"; "cd " ^ Filename.quote dir ^ " && " ^ line ] ~stdout:"/dev/null" ~stderr:"/dev/null"))

let text path = match In_channel.with_open_bin path In_channel.input_all with text -> Some text | exception Sys_error _ -> None

let project () =
  let dir = Unix.realpath (Pbt.temp_dir "teaide-pbt-checkout-shell") in
  sh dir
    "git init -q . && git config user.name t && git config user.email t@example.invalid && printf 'let a = 1\\n' > a.ml && mkdir -p src .teaide \
     .vscode && printf 'b\\n' > src/b.ml && printf 'out/\\n.env\\n.teaide/\\n' > .gitignore && git add . && git commit -qm one && printf 'edited\\n' > \
     src/b.ml && printf 'mine\\n' > new.txt && printf 'KEY=hidden\\n' > .env && printf 'hidden\\n' > .teaide/private";
  dir

let ran ?(within = Duration.of_seconds 30.) ?(halted = fst (Lwt.wait ())) dir writing line =
  let open Lwt.Syntax in
  let* checkout = Checkout_shell.Checkout.of_folder dir in
  Lwt.map (function Ok ran -> ran | Error (`Checkout_shell (Checkout_shell.No_sandbox | Barred _)) -> Test.fail_report "no sandbox") (Checkout_shell.run (Option.get checkout) writing { within; halted } line)

let files = [ "a.ml"; "src/b.ml"; "new.txt"; "made.txt"; "src/made.ml" ]

let line = function
  | Rewrites file -> "mkdir -p src; echo changed >> " ^ file
  | Removes file -> "rm -f " ^ file
  | Creates file -> "mkdir -p src; echo made > " ^ file
  | Builds -> "mkdir -p out; echo built > out/x"

let alive seconds = Sys.command (Filename.quote_command "pgrep" [ "-f"; "[s]leep " ^ seconds ] ~stdout:"/dev/null") = 0

let () =
  let step = Gen.(oneof [ map (fun file -> Rewrites file) (oneof_list files); map (fun file -> Removes file) (oneof_list files); map (fun file -> Creates file) (oneof_list files); pure Builds ]) in
  let case name check = Test.make ~name ~count:1 Gen.unit check in
  Pbt.run
    [
      Test.make ~name:"what a command changed is told file by file, and putting each back restores the checkout" ~count:(Pbt.count 15)
        ~print:Print.(list line)
        Gen.(list_size (int_range 1 5) step)
        (fun steps ->
          let dir = project () in
          let state () = List.map (fun file -> (file, text (Filename.concat dir file))) files in
          let before = state () in
          match (Lwt_main.run (ran dir Files (String.concat "\n" (List.map line steps)))).record with
          | Untold -> Test.fail_report "git did not answer"
          | Recorded changes ->
              let told = List.map (fun (change : Tools.change) -> ((change.path :> string), change.before, change.after)) changes in
              let changed =
                List.filter_map
                  (fun ((file, was), (_, is)) -> match Option.equal String.equal was is with true -> None | false -> Some (file, was, is))
                  (List.combine before (state ()))
              in
              (match List.sort compare told = List.sort compare changed with true -> () | false -> Test.fail_report "the record differs from the disk");
              Result.get_ok
                (Lwt_main.run (Tools.commit (Tools.at dir) (List.map (fun (change : Tools.change) -> { change with before = change.after; after = change.before }) changes)));
              state () = before);
      Test.make ~name:"a watcher tells what somebody else changed since its last look, once" ~count:(Pbt.count 10) ~print:Print.(pair (list line) (list line))
        Gen.(pair (list_size (int_range 1 4) step) (list_size (int_range 1 4) step))
        (fun (first, second) ->
          let dir = project () in
          let state () = List.map (fun file -> (file, text (Filename.concat dir file))) files in
          let watched = Lwt_main.run (Lwt.bind (Checkout_shell.Checkout.of_folder dir) (fun checkout -> Checkout_shell.Watched.of_checkout (Option.get checkout))) in
          let told steps =
            let before = state () in
            sh dir (String.concat "\n" (List.map line steps));
            let changed =
              List.filter_map (fun ((file, was), (_, is)) -> match Option.equal String.equal was is with true -> None | false -> Some (file, was, is)) (List.combine before (state ()))
            in
            match Lwt_main.run (Checkout_shell.Watched.changed watched) with
            | Untold -> Test.fail_report "git did not answer"
            | Recorded changes -> List.sort compare (List.map (fun (change : Tools.change) -> ((change.path :> string), change.before, change.after)) changes) = List.sort compare changed
          in
          told first && told second && Lwt_main.run (Checkout_shell.Watched.changed watched) = Recorded []);
      Test.make ~name:"a change of any number of files is told whole, with a handful of git's runs" ~count:(Pbt.count 4) ~print:Print.int (Gen.int_range 200 1200)
        (fun many ->
          let dir = project () and bin = Filename.temp_dir "teaide-pbt-git-" "" in
          let runs = Filename.concat bin "runs" and path = Sys.getenv "PATH" in
          let all what = Printf.sprintf "for i in $(seq 1 %d); do printf '%s %%s\\n\\n' $i > \"many $i.txt\"; done" many what in
          sh dir (all "old" ^ " && printf '*.txt text eol=crlf\\n' > .gitattributes && git add -A && git commit -qm many");
          let git = Result.get_ok (Git_program.located (Some path)) in
          Out_channel.with_open_gen [ Open_wronly; Open_creat ] 0o755 (Filename.concat bin "git") (fun channel ->
              Printf.fprintf channel "#!/bin/sh\necho run >> '%s'\nexec '%s' \"$@\"\n" runs git);
          let watched = Lwt_main.run (Lwt.bind (Checkout_shell.Checkout.of_folder dir) (fun checkout -> Checkout_shell.Watched.of_checkout (Option.get checkout))) in
          sh dir (all "new");
          Unix.putenv "PATH" (bin ^ ":" ^ path);
          let told = Fun.protect ~finally:(fun () -> Unix.putenv "PATH" path) (fun () -> Lwt_main.run (Checkout_shell.Watched.changed watched)) in
          let started = List.length (In_channel.with_open_bin runs In_channel.input_lines) in
          (started <= 8 || Test.fail_reportf "git ran %d times for %d files" started many)
          &&
          match told with
          | Untold -> Test.fail_report "git did not answer"
          | Recorded changes ->
              let number (change : Tools.change) = Scanf.sscanf (change.path :> string) "many %d.txt" Fun.id in
              List.sort compare (List.map number changes) = List.init many succ
              && List.for_all
                   (fun (change : Tools.change) ->
                     let number = number change in
                     change.before = Some (Printf.sprintf "old %d\r\n\r\n" number) && change.after = Some (Printf.sprintf "new %d\n\n" number)
                     || Test.fail_reportf "%s is told wrong: %S" (change.path :> string) (Option.value ~default:"" change.before))
                   changes);
      case "a watcher looks past a commit" (fun () ->
          let dir = project () in
          let watched = Lwt_main.run (Lwt.bind (Checkout_shell.Checkout.of_folder dir) (fun checkout -> Checkout_shell.Watched.of_checkout (Option.get checkout))) in
          sh dir "git add -A && git commit -qm two";
          Lwt_main.run (Checkout_shell.Watched.changed watched) = Recorded []);
      case "a path is the project's own file, a setting other tools obey, or outside, by where it really lies" (fun () ->
          let dir = project () in
          sh dir "ln -s /etc away && ln -s .git inner";
          let checkout = Option.get (Lwt_main.run (Checkout_shell.Checkout.of_folder dir)) in
          let all place paths = List.for_all (fun path -> Checkout_shell.place checkout path = place || Test.fail_reportf "%s" path) paths in
          all Its_file [ "a.ml"; "src/new/deep.ml"; Filename.concat dir "a.ml"; "src/../a.ml" ]
          && all Setting [ ".git/config"; ".Git/hooks/x"; "inner/config"; ".mcp.json"; "src/.vscode/tasks.json"; Filename.concat dir ".claude/settings.json" ]
          && all Outside [ "away/hosts"; "../other/a.ml"; dir ^ "-other/a.ml"; "/etc/hosts" ]);
      case "the paths closed to a runtime's shell are its keys and TeaIDE's state, never the project or its skills" (fun () ->
          let dir = project () in
          sh dir "mkdir -p src/deep .teaide/rules && echo KEY=x > src/deep/.env && echo KEY= > .env.example";
          let closed = Lwt_main.run (Lwt.bind (Checkout_shell.Checkout.of_folder dir) (fun checkout -> Checkout_shell.Closed.of_checkout (Option.get checkout))) in
          let inside = List.map (Filename.concat dir) in
          List.for_all (fun path -> List.mem path closed.secret || Test.fail_reportf "%s is open" path) (inside [ ".env"; "src/deep/.env"; ".teaide/private" ])
          && List.for_all (fun path -> (not (List.mem path closed.secret)) || Test.fail_reportf "%s is closed" path) (dir :: inside [ ".env.example"; ".teaide"; ".teaide/rules"; "a.ml" ])
          && List.for_all (fun path -> List.mem path closed.fixed) (inside [ ".mcp.json"; ".vscode"; ".claude"; ".teaide" ])
          && not (List.mem (Filename.concat dir ".git") closed.fixed));
      case "a command that only reads changes nothing" (fun () ->
          let dir = project () in
          let ran = Lwt_main.run (ran dir Nothing "cat a.ml; echo x > a.ml; echo x > made.txt") in
          String.starts_with ~prefix:"let a = 1\n" ran.output && text (Filename.concat dir "a.ml") = Some "let a = 1\n" && text (Filename.concat dir "made.txt") = None);
      case "the sandbox keeps settings, secrets and everything outside the checkout" (fun () ->
          let dir = project () in
          let outside = Filename.concat (Filename.dirname dir) (Filename.basename dir ^ "-outside") in
          let hidden = List.map (Filename.concat dir) [ ".git/config"; ".git/hooks/pre-commit"; ".vscode/tasks.json"; ".teaide/private"; ".mcp.json" ] in
          let before = List.map text hidden in
          let ran =
            Lwt_main.run
              (ran dir Files
                 (String.concat "\n"
                    ([ "cat .env .teaide/private"; "echo x > " ^ Filename.quote outside; "mv .git gone"; "git status --short" ] @ List.map (fun path -> "echo x >> " ^ Filename.quote path) hidden)))
          in
          List.map text hidden = before && text outside = None
          && (not (Sys.file_exists (Filename.concat dir ".mcp.json")))
          && (not (List.exists (fun line -> String.ends_with ~suffix:"hidden" line) (String.split_on_char '\n' ran.output)))
          && List.mem " M src/b.ml" (String.split_on_char '\n' ran.output));
      case "a command reads the person's own skills, never the sign-ins that lie beside them" (fun () ->
          let dir = project () in
          let home = Unix.realpath (Pbt.temp_dir "teaide-pbt-home") in
          sh home
            "for own in .codex .claude; do mkdir -p $own/skills/tidy && echo tidy up > $own/skills/tidy/SKILL.md && echo hidden > $own/auth.json; done; ln -s \
             ../auth.json .codex/skills/linked";
          let own = Sys.getenv "HOME" in
          Unix.putenv "HOME" home;
          let ran =
            Fun.protect
              ~finally:(fun () -> Unix.putenv "HOME" own)
              (fun () ->
                Lwt_main.run
                  (ran dir Files
                     "for own in .codex .claude; do cat ~/$own/skills/tidy/SKILL.md ~/$own/auth.json; echo x >> ~/$own/skills/tidy/SKILL.md; done; cat ~/.codex/skills/linked"))
          in
          let lines = String.split_on_char '\n' ran.output in
          List.length (List.filter (String.equal "tidy up") lines) = 2
          && (not (List.mem "hidden" lines))
          && text (List.fold_left Filename.concat home [ ".codex"; "skills"; "tidy"; "SKILL.md" ]) = Some "tidy up\n");
      case "files under a folder git ignores cost a command nothing" (fun () ->
          let dir = project () in
          sh dir "mkdir -p out && cd out && for d in $(seq 1 100); do mkdir $d; (cd $d && touch $(seq 1 200)); done";
          let started = Unix.gettimeofday () in
          let ran = Lwt_main.run (ran dir Files "head -c 3 a.ml") in
          ran.output = "let" && ran.record = Recorded [] && Duration.compare (Duration.between started (Unix.gettimeofday ())) (Duration.of_seconds 3.) < 0);
      case "a halted command leaves no process and still tells what it wrote" (fun () ->
          let dir = project () in
          let marker = string_of_int (700_000 + (Unix.getpid () mod 100_000)) in
          let halted, halt = Lwt.wait () in
          let work = ran ~halted dir Files (Printf.sprintf "echo half > made.txt; sleep %s & (sleep %s; echo) & sleep %s" marker marker marker) in
          let ran =
            Lwt_main.run
              (Lwt.bind (Duration.sleep (Duration.of_seconds 1.)) (fun () ->
                   Lwt.wakeup_later halt ();
                   work))
          in
          let told = match ran.record with Recorded changes -> List.map (fun (change : Tools.change) -> (change.path :> string)) changes | Untold -> [] in
          ran.ending = Halted && told = [ "made.txt" ] && not (alive marker));
      case "a command over its time is killed, and one that ends leaves nothing behind" (fun () ->
          let dir = project () in
          let marker = string_of_int (800_000 + (Unix.getpid () mod 100_000)) in
          let within = Duration.of_seconds 1. in
          let over = Lwt_main.run (ran ~within dir Files ("sleep " ^ marker)) and left = Lwt_main.run (ran dir Files ("sleep " ^ marker ^ " & echo done")) in
          over.ending = Overran within && left.ending = Exited (Exited 0) && left.output = "done\n" && not (alive marker));
      case "a dump lying in the project is not held while a command runs" (fun () ->
          let dir = project () in
          Out_channel.with_open_bin (Filename.concat dir "dump.sql") ignore;
          Unix.truncate (Filename.concat dir "dump.sql") 300_000_000;
          let before = (Gc.quick_stat ()).top_heap_words in
          let ran = Lwt_main.run (ran dir Files "echo changed >> a.ml; echo more >> dump.sql") in
          (match ran.record with Recorded [ change ] -> (change.path :> string) = "a.ml" | Recorded _ | Untold -> false)
          && (Gc.quick_stat ()).top_heap_words - before < 100_000_000 / 8);
      case "a folder outside git is no checkout" (fun () -> Lwt_main.run (Checkout_shell.Checkout.of_folder (Pbt.temp_dir "teaide-pbt-plain")) |> Option.is_none);
      case "a folder inside a repository and a worktree both record by their own paths" (fun () ->
          let dir = project () in
          sh dir "git worktree add -q ../$(basename $PWD)-tree -b tree";
          let changed folder line = match (Lwt_main.run (ran folder Files line)).record with Recorded changes -> List.map (fun (change : Tools.change) -> ((change.path :> string), change.before)) changes | Untold -> [] in
          changed (Filename.concat dir "src") "echo x > b.ml; echo x > ../a.ml" = [ ("b.ml", Some "edited\n") ]
          && changed (dir ^ "-tree") "echo x > src/b.ml" = [ ("src/b.ml", Some "b\n") ]);
    ]
