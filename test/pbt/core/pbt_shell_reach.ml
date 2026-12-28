open QCheck2

(** The kind of change a writing line is expected to be read as. *)
type kind = Writes | Removes | Moves | Temp | Git | Sqlite | Runs | Unfollowed

let () =
  let reading =
    [
      "ls -la";
      "cat README.md";
      "git log --oneline -5";
      "git --no-pager diff HEAD";
      "grep -n 'let a' src/a.ml";
      "echo hi > /dev/null";
      "printf '%s\\n' \"$HOME\" 2>&1";
      "wc -l < README.md";
      "sqlite3 -readonly shop.db .tables";
      "if [ ! -x tool ]; then echo missing; exit 127; fi";
      "mdfind -onlyin ~ 'kMDItemFSName == sqlgg'";
      "gh repo list --limit 200 --json name,url";
      "gh search repos sqlgg --json fullName,url --limit 5";
      "x=$?";
      "[ $x -ne 0 ] && exit $x";
      "cat <<'SQL'\nselect 1;\nSQL";
      "$tool --version";
      "opam switch list 2>&1 | head";
      "d=$(mktemp -d) || exit 1\ncat > \"$d/query.sql\" <<'SQL'\nselect * from t;\nSQL\nwc -c \"$d/query.sql\"\nrm -rf \"$d\"";
    ]
  in
  let writing =
    [
      ("echo x > out.txt", Writes);
      ("echo x >> src/a.ml", Writes);
      ("printf x 1> notes.md", Writes);
      ("touch made.txt", Writes);
      ("ls | tee listing.txt", Writes);
      ("rm -rf build", Removes);
      ("d=$(mktemp -d)\nrm -rf \"$d\"", Removes);
      ("rm -rf \"$d/\"", Removes);
      ("mv README.md GONE.md", Moves);
      ("cp src/a.ml src/b.ml", Moves);
      ("mktemp query.XXXX", Temp);
      ("git commit -m wip", Git);
      ("git push", Git);
      ("git log --output=x", Git);
      ("sqlite3 shop.db 'delete from orders'", Sqlite);
      ("sqlite3 -readonly shop.db < queries.sql", Sqlite);
      ("_build/default/src/cli.exe -gen xml -", Runs);
      ("ls $(touch x)", Writes);
      ("python3 -c 'print(1)'", Runs);
      ("gh repo create sqlgg --public", Runs);
      ("gh repo view ygrek/sqlgg --web", Runs);
      ("$tool build", Unfollowed);
      ("echo `id`", Unfollowed);
      ("for f in $(rm -rf build); do echo hi; done", Removes);
      ("for f in a b; do test -d $f || rm -rf $f; done", Removes);
      ("for f in a; do opam install x; done", Runs);
      ("(cd src && ls)", Unfollowed);
      ("cat <<SQL\nselect 1;\nSQL", Unfollowed);
      ("cat <<'NEVER_ENDS'\nselect 1;", Unfollowed);
    ]
  in
  let kind_of : Shell_reach.change -> kind = function
    | Writes_into _ -> Writes
    | Removes _ -> Removes
    | Moves _ -> Moves
    | Temp_outside _ -> Temp
    | Git_writes _ -> Git
    | Sqlite_unchecked -> Sqlite
    | Runs _ -> Runs
    | Unfollowed _ -> Unfollowed
  in
  let joint = Gen.oneof_list [ "\n"; "; "; " && "; " || " ] in
  let joined lines joints =
    String.concat ""
      (List.concat
         (List.mapi
            (fun at line ->
              (match (at, String.ends_with ~suffix:"\nSQL" (List.nth lines (max 0 (at - 1)))) with
              | 0, _ -> []
              | _, true -> [ "\n" ]
              | _, false when String.starts_with ~prefix:"d=$(mktemp" line -> [ " && " ]
              | _, false -> [ List.nth joints ((at - 1) mod List.length joints) ])
              @ [ line ])
            lines))
  in
  let script lines = Gen.(map (fun joints -> joined lines joints) (list_size (return (max 1 (List.length lines))) joint)) in
  let home = Filename.concat (Filename.temp_dir "pbt-home-reads" "") "home" in
  let write path text =
    let rec made folder = match Sys.file_exists folder with true -> () | false -> made (Filename.dirname folder); Sys.mkdir folder 0o755 in
    made (Filename.dirname path);
    Out_channel.with_open_bin path (fun channel -> output_string channel text)
  in
  let project = List.fold_left Filename.concat home [ "Work"; "shop" ] in
  let checkout = List.fold_left Filename.concat home [ "code"; "tool" ] in
  List.iter (fun (path, text) -> write (Filename.concat project path) text) [ ("README.md", "# shop\n"); ("src/a.ml", "let a = 1\n"); ("src/b.ml", "let b = 2\n"); (".env", "KEY=1\n"); (".env.local", "KEY=2\n") ];
  List.iter (fun (path, text) -> write (Filename.concat checkout path) text) [ ("README.md", "# tool\n"); (".git/HEAD", "ref: refs/heads/main\n") ];
  write (List.fold_left Filename.concat home [ "Documents"; "notes.txt" ]) "private\n";
  List.iter (fun path -> write (List.fold_left Filename.concat home (".opam" :: path)) "") [ [ "default"; "bin"; "dune" ]; [ "default"; "lib"; "qcheck-core"; "META" ]; [ "test54"; "bin"; "dune" ] ];
  let homed = List.filter (fun (secret : Shell_reach.Secret.t) -> match secret with Processes | Dotenv -> false | _ -> true) Shell_reach.Secret.all in
  List.iter (fun secret -> write (List.fold_left Filename.concat home [ Shell_reach.Secret.path secret; "key" ]) "secret\n") homed;
  Unix.symlink (List.fold_left Filename.concat home [ ".ssh"; "key" ]) (Filename.concat project "linked");
  let ground = { Shell_reach.home; projects = [ project ] } in
  let unasked text = match (Shell_reach.of_script text, Shell_reach.exposure ground (Script text)) with Reads, Shareable -> `Unasked | Reads, Private _ | Changes _, _ -> `Asked in
  let secret_read =
    Gen.(
      let* secret = oneof_list homed in
      let place = Filename.quote (Shell_reach.Secret.path secret) in
      let starred = Filename.quote (String.sub (Shell_reach.Secret.path secret) 0 (String.length (Shell_reach.Secret.path secret) - 1)) ^ "*" in
      let* reader = oneof_list [ "cat"; "head -5"; "tail -n 3"; "grep -n key"; "wc -l"; "ls -la"; "stat"; "/bin/cat"; "diff README.md"; "jq ."; "cut -c1-3"; "rg -n x" ] in
      oneof_list
        [
          Printf.sprintf "%s ~/%s/key" reader place;
          Printf.sprintf "%s \"$HOME\"/%s/key" reader place;
          Printf.sprintf "%s %s" reader (Filename.quote (List.fold_left Filename.concat home [ Shell_reach.Secret.path secret; "key" ]));
          Printf.sprintf "cd ~/%s && %s key" place reader;
          Printf.sprintf "cd %s; %s ../../%s/key" project reader place;
          Printf.sprintf "%s ~/%s/k*" reader place;
          Printf.sprintf "%s ~/%s/key" reader starred;
          Printf.sprintf "%s < ~/%s/key" reader place;
          Printf.sprintf "echo $(cat ~/%s/key)" place;
          Printf.sprintf "d=$(mktemp -d) || exit 1\ncp ~/%s/key \"$d/k\"\ncat \"$d/k\"" place;
          Printf.sprintf "cd %s && cat .env" project;
          Printf.sprintf "head %s/.env.local" project;
          Printf.sprintf "cat %s/linked" project;
          Printf.sprintf "cat ~/Documents/notes.txt";
          Printf.sprintf "grep -r key ~";
          Printf.sprintf "rg key /";
          "env"; "printenv AWS_SECRET_ACCESS_KEY"; "set"; "export"; "echo \"$AWS_SECRET_ACCESS_KEY\""; "jq -n env"; "cat /proc/self/environ";
          "sqlite3 -readonly shop.db \"select readfile('/etc/hosts')\"";
        ])
  in
  let project_read =
    Gen.(
      let* reader =
        oneof_list
          [
            "cat README.md"; "head -5 src/a.ml"; "ls -la"; "ls src"; "git log --oneline -5"; "git status"; "git diff HEAD"; "grep -rn let src"; "rg -n let";
            "wc -l src/*.ml"; "cat src/*.ml"; "du -sh ."; "stat README.md"; "jq . package.json"; "grep -n shop README.md"; "uname -a"; "date +%Y"; "whoami";
            "which git"; "pwd"; "echo \"$HOME\""; "ls ~"; "ls -la ~/Work"; "printf '%s\\n' \"$PATH\""; "cat " ^ Filename.concat checkout "README.md";
          ]
      in
      oneof_list [ Printf.sprintf "cd %s && %s" project reader; Printf.sprintf "cd ~/Work/shop; %s" reader ])
  in
  let compound ~listed ~body =
    let rec grown depth =
      Gen.(
        let* name = oneof_list [ "s"; "f"; "each" ] in
        let* words = listed in
        let* inner = list_size (int_range 1 3) (match depth with 0 -> body | _ -> oneof [ body; grown (depth - 1) ]) in
        let* joints = list_size (return (List.length inner)) (oneof_list [ "; "; " && "; " || "; " | "; "\n" ]) in
        let* wrap = oneof_list [ `Bare; `If; `Braced ] in
        let lines = String.concat "" (List.mapi (fun at line -> (match at with 0 -> "" | _ -> List.nth joints at) ^ line) inner) in
        let looped = Printf.sprintf "for %s in %s; do %s; done" name words (String.concat ("$" ^ name) (String.split_on_char '@' lines)) in
        return
          (match wrap with
          | `Bare -> looped
          | `If -> Printf.sprintf "if [ -d ~ ]; then %s; fi" looped
          | `Braced -> Printf.sprintf "{ %s; } 2>&1 | head" looped))
    in
    Gen.(int_range 0 2 >>= grown)
  in
  let looked = Gen.oneof_list [ "echo @"; "@ --version"; "ls @ 2>&1"; "test -d @ && echo @"; "[ -e @ ] || echo none"; "if [ -d @/lib ] && [ -d @/bin ]; then echo FOUND @; fi"; "opam switch show 2>&1"; "wc -l @/lib/x 2>&1" ] in
  let places = Gen.oneof_list [ "~/.opam/*/bin/dune"; "$HOME/.opam/*/"; "~/Work/shop/src/*.ml ~/Work/shop/README.md"; "one two"; "/usr/bin/*" ] in
  let project_files = Gen.oneof_list [ "~/Work/shop/src/*.ml"; "\"$HOME\"/Work/shop/README.md"; "~/Work/shop/src/b.ml" ] in
  Pbt.run
    [
      Test.make ~name:"D111: a script made only of commands TeaIDE knows read, writing only to /dev/null or a guarded mktemp folder, reads"
        ~count:(Pbt.count 300) ~print:Fun.id
        Gen.(bind (list_size (int_range 1 6) (oneof_list reading)) script)
        (fun text -> match Shell_reach.of_script text with Reads -> true | Changes change -> Test.fail_reportf "read as a change: %s" (Shell_reach.said change));
      Test.make ~name:"D111: a temp folder that may not have been made is no place to remove in" ~count:1 ~print:Fun.id
        (Gen.return "ls || d=$(mktemp -d) || exit 1\nrm -rf \"$d\"/src")
        (fun text -> match Shell_reach.of_script text with Changes (Removes _) -> true | Changes _ | Reads -> Test.fail_report "not read as a removal");
      Test.make ~name:"D111: one writing line anywhere in a reading script makes it a change, read as the kind of change that line is"
        ~count:(Pbt.count 400)
        ~print:(fun (text, _) -> text)
        Gen.(
          bind
            (triple (list_size (int_range 0 3) (oneof_list reading)) (oneof_list writing) (list_size (int_range 0 3) (oneof_list reading)))
            (fun (before, (line, kind), after) -> map (fun text -> (text, kind)) (script (before @ [ line ] @ after))))
        (fun (text, kind) ->
          match Shell_reach.of_script text with
          | Changes change when kind_of change = kind -> true
          | Changes change -> Test.fail_reportf "read as another change: %s" (Shell_reach.said change)
          | Reads -> Test.fail_report "a script that writes was read as only reading");
      Test.make ~name:"D111: reading a script never fails, and anything after a reading script that writes makes it a change"
        ~count:(Pbt.count 500) ~print:Fun.id
        Gen.(string_size ~gen:(oneof_list [ 'a'; 'l'; 's'; ' '; '-'; ';'; '&'; '|'; '>'; '<'; '\''; '"'; '$'; '('; ')'; '`'; '\\'; '\n'; '#'; '{'; '}'; '*'; '='; 'd' ]) (int_range 0 40))
        (fun noise ->
          match (Shell_reach.of_script noise, Shell_reach.of_script ("ls\n" ^ noise ^ "\nrm -rf build")) with
          | _, Reads -> Test.fail_report "an rm after noise was read as only reading"
          | (Reads | Changes _), Changes _ -> true);
      Test.make ~name:"D111: QueryLab's generator script is a change because it runs the project's own binary" ~count:1 ~print:Fun.id
        (Gen.return
           "if [ ! -x _build/default/src/cli.exe ]; then echo '@@ql-not-built'; exit 127; fi\nd=$(mktemp -d) || exit 1\ncat > \"$d/query.sql\" <<'QUERYLAB_SQL'\nSELECT 1;\nQUERYLAB_SQL\n_build/default/src/cli.exe -gen xml -dialect mysql -static-header \"$d/query.sql\" 2>&1\nx=$?\nprintf '\\n@@ql-xml-end\\n'\n_build/default/src/cli.exe -gen caml -dialect mysql -static-header \"$d/query.sql\" 2>&1\ng=$?\nrm -rf \"$d\"\n[ $g -ne 0 ] && exit $g\nexit $x")
        (fun text ->
          match Shell_reach.of_script text with
          | Changes (Runs "_build/default/src/cli.exe") -> true
          | Changes change -> Test.fail_reportf "read as %s" (Shell_reach.said change)
          | Reads -> Test.fail_report "read as only reading");
      Test.make ~name:"Home reads: no command whose words reach a secret place, the environment or a file outside the projects runs unasked"
        ~count:(Pbt.count 400) ~print:Fun.id
        Gen.(
          bind
            (triple (list_size (int_range 0 2) project_read) secret_read (list_size (int_range 0 2) project_read))
            (fun (before, line, after) -> return (String.concat "\n" (before @ [ line ] @ after))))
        (fun text -> match unasked text with `Asked -> true | `Unasked -> Test.fail_report "ran without asking");
      Test.make ~name:"a for loop, if, [ ], && and || and pipes around commands that only read are a read, and ask nothing"
        ~count:(Pbt.count 300) ~print:Fun.id
        (compound ~listed:places ~body:looked)
        (fun text ->
          match (Shell_reach.of_script text, Shell_reach.exposure ground (Script text)) with
          | Reads, Shareable -> true
          | Reads, Private read -> Test.fail_reportf "asked: %s" (Shell_reach.told read)
          | Changes change, _ -> Test.fail_reportf "read as a change: %s" (Shell_reach.said change));
      Test.make ~name:"a loop's variable stands for each word it goes over: reading a project's files through it asks nothing"
        ~count:(Pbt.count 150) ~print:Fun.id
        (compound ~listed:project_files ~body:(Gen.oneof_list [ "head -3 @"; "cat @ | wc -l"; "grep -n let @ 2>/dev/null" ]))
        (fun text -> match unasked text with `Unasked -> true | `Asked -> Test.fail_report "asked");
      Test.make ~name:"a loop whose variable reaches a secret place asks" ~count:(Pbt.count 150) ~print:Fun.id
        Gen.(
          let* secret = oneof_list homed in
          compound
            ~listed:(oneof_list [ Printf.sprintf "~/%s/*" (Filename.quote (Shell_reach.Secret.path secret)); Printf.sprintf "README.md ~/%s/key" (Filename.quote (Shell_reach.Secret.path secret)) ])
            ~body:(oneof_list [ "cat @"; "head -1 @ | wc -c"; "grep -n key @" ]))
        (fun text -> match unasked text with `Asked -> true | `Unasked -> Test.fail_report "ran without asking");
      Test.make ~name:"an rm anywhere in a compound, in a loop's body or around it, makes it a change" ~count:(Pbt.count 300) ~print:Fun.id
        Gen.(
          let* removing = oneof_list [ "rm -rf @"; "rm -f build/log"; "rmdir @/lib" ] in
          let* read = compound ~listed:places ~body:looked in
          let* inside = compound ~listed:places ~body:(map (fun looked -> looked ^ " && " ^ removing) looked) in
          let* placed = oneof_list [ `Inside; `Before; `After ] in
          let gone = String.concat "$x" (String.split_on_char '@' removing) in
          return (match placed with `Inside -> inside | `Before -> gone ^ "; " ^ read | `After -> read ^ " && " ^ gone))
        (fun text -> match Shell_reach.of_script text with Changes (Removes _) -> true | Changes change -> Test.fail_reportf "read as %s" (Shell_reach.said change) | Reads -> Test.fail_report "read as only reading");
      Test.make ~name:"the two lines the founder's Codex ran read, and ask nothing" ~count:1 ~print:Fun.id
        (Gen.return
           [
            "ls ~/.opam/*/bin/dune 2>&1; ls .teaide 2>&1; cat .teaide/toolchain.json 2>&1; opam switch list 2>&1 | head; for s in ~/.opam/*/bin/dune; do echo $s; $s --version; done";
            "head -5 _build/log 2>&1; for s in $HOME/.opam/*/; do if [ -d $s/lib/ppx_deriving_yojson ] && [ -d $s/lib/qcheck-core ]; then echo FOUND $s; fi; done; opam switch show 2>&1";
           ]
        |> Gen.map (String.concat "\n"))
        (fun text ->
          match (Shell_reach.of_script text, Shell_reach.exposure ground (Contained { folder = project; script = text })) with
          | Reads, Shareable -> true
          | Reads, Private read -> Test.fail_reportf "asked: %s" (Shell_reach.told read)
          | Changes change, _ -> Test.fail_reportf "read as a change: %s" (Shell_reach.said change));
      Test.make ~name:"Home reads: reading inside a project, a git checkout or the system never asks" ~count:(Pbt.count 300) ~print:Fun.id
        Gen.(map (String.concat "\n") (list_size (int_range 1 4) project_read))
        (fun text ->
          match (Shell_reach.of_script text, Shell_reach.exposure ground (Script text)) with
          | Reads, Shareable -> true
          | Reads, Private read -> Test.fail_reportf "asked: %s" (Shell_reach.told read)
          | Changes change, _ -> Test.fail_reportf "read as a change: %s" (Shell_reach.said change));
    ]
