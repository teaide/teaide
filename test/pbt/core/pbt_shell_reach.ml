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
      ("$tool --version", Unfollowed);
      ("echo `id`", Unfollowed);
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
              | _, false -> [ List.nth joints ((at - 1) mod List.length joints) ])
              @ [ line ])
            lines))
  in
  let script lines = Gen.(map (fun joints -> joined lines joints) (list_size (return (max 1 (List.length lines))) joint)) in
  Pbt.run
    [
      Test.make ~name:"D111: a script made only of commands TeaIDE knows read, writing only to /dev/null or a guarded mktemp folder, reads"
        ~count:(Pbt.count 300) ~print:Fun.id
        Gen.(bind (list_size (int_range 1 6) (oneof_list reading)) script)
        (fun text -> match Shell_reach.of_script text with Reads -> true | Changes change -> Test.fail_reportf "read as a change: %s" (Shell_reach.said change));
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
    ]
