open QCheck2

(** A part of a generated command: a read-only program with its arguments, or a line that must never be bound per program. *)
type piece = Reading of { program : string; words : string list; named : string } | Forbidden of string

(** How a generated command joins two parts. *)
type joint = Then | And | Or | Pipe

let () =
  let reading =
    List.map
      (fun (program, words, named) -> Reading { program; words; named })
      [
        ("cat", [ "a.ml" ], "cat");
        ("cat", [ "b c.txt" ], "cat");
        ("cat", [ "it's.txt" ], "cat");
        ("grep", [ "-n"; "let x"; "src/a.ml" ], "grep");
        ("ls", [ "-la" ], "ls");
        ("head", [ "-n"; "5" ], "head");
        ("tail", [ "-n"; "3"; "f" ], "tail");
        ("wc", [ "-l" ], "wc");
        ("sort", [ "-rn" ], "sort");
        ("uniq", [ "-c" ], "uniq");
        ("git", [ "log"; "--oneline"; "-5" ], "git log");
        ("git", [ "status"; "--short" ], "git status");
        ("git", [ "diff"; "HEAD~1" ], "git diff");
        ("git", [ "branch"; "-a" ], "git branch");
        ("find", [ "."; "-name"; "*.ml" ], "find");
        ("sed", [ "-n"; "s/a/b/p"; "f" ], "sed");
        ("sed", [ "-e"; "1d"; "-e"; "$d"; "f" ], "sed");
        ("awk", [ "{print $1}"; "f" ], "awk");
        ("jq", [ ".x | .y"; "f.json" ], "jq");
        ("diff", [ "a"; "b" ], "diff");
        ("echo", [ "hi there" ], "echo");
        ("pwd", [], "pwd");
        ("tree", [ "-L"; "2" ], "tree");
        ("rg", [ "-n"; "foo(bar)" ], "rg");
        ("stat", [ "f" ], "stat");
        ("which", [ "ocaml" ], "which");
        ("file", [ "f" ], "file");
      ]
  in
  let parsed_forbidden =
    [
      "rm x";
      "rm -rf /";
      "cat >out";
      "cat a >>out";
      "echo x >f";
      "curl https://example.com";
      "wget https://example.com";
      "ssh host";
      "git push";
      "git fetch";
      "git pull";
      "git commit -m x";
      "git branch new";
      "git -c core.pager=sh log";
      "git log --output=x";
      "sh -c ls";
      "bash x.sh";
      "python3 x.py";
      "node x.js";
      "eval ls";
      "xargs rm";
      "xargs cat";
      "npm install";
      "pip install x";
      "brew install x";
      "opam install x";
      "sudo ls";
      "sed -i s/a/b/ f";
      "sed 's/a/b/w out' f";
      "sed -n '1e date' f";
      "find . -delete";
      "find . -exec rm '{}' +";
      "sort -o out f";
      "sort -no out f";
      "awk 'BEGIN{system(\"rm x\")}'";
      "awk '{print > \"f\"}'";
      "A=1 cat f";
      "GIT_EXTERNAL_DIFF=rm git diff";
      "mv a b";
      "cp a b";
      "tee f";
      "touch f";
      "mkdir d";
      "tree -o out";
      "uniq a b";
      "uniq - out";
      "uniq -- -a -b";
      "sort --output=out f";
      "sort --outp=out f";
      "sort --o out f";
      "sort --compress-prog=sh f";
      "file --comp -m f";
      "git diff --outp=x";
      "rg --pre=sh x";
      "ls | sh";
      "dd if=a of=b";
      "chmod +x f";
      "ls >/tmp/x 2>&1";
      "cat a.ml >a.ml";
      "./cat a";
      "/bin/rm x";
      "grep x *.ml >hits";
      "sed s/a/b/ *.ml";
    ]
  in
  let raw_forbidden =
    [ "cat $(rm x)"; "cat \"$(rm x)\""; "grep x `rm y`"; "ls $HOME"; "cat f &"; "(ls)"; "cat <<EOF\nx\nEOF"; "{ ls; }"; "ls <(rm x)"; "echo ${x:-y}"; "if true; then rm x; fi"; "ls # c" ]
  in
  let forbidden = List.map (fun line -> Forbidden line) (parsed_forbidden @ raw_forbidden) in
  let quoted word =
    let safe = String.for_all (function 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' | '.' | '/' | ':' | '@' | '%' | '+' | ',' | '-' | '=' -> true | _ -> false) word in
    Gen.map
      (fun style ->
        match (style, safe) with
        | `Bare, true -> word
        | (`Bare | `Single), _ -> "'" ^ String.concat "'\\''" (String.split_on_char '\'' word) ^ "'"
        | `Double, _ -> "\"" ^ String.concat "" (List.map (function ('\\' | '$' | '`' | '"') as c -> "\\" ^ String.make 1 c | c -> String.make 1 c) (List.of_seq (String.to_seq word))) ^ "\""
        | `Escaped, _ ->
            String.concat "" (List.map (function ('A' .. 'Z' | 'a' .. 'z' | '0' .. '9') as c -> String.make 1 c | c -> "\\" ^ String.make 1 c) (List.of_seq (String.to_seq word))))
      (Gen.oneof_list [ `Bare; `Single; `Double; `Escaped ])
  in
  let spaced = Gen.oneof_list [ " "; "  "; "\t" ] in
  let rendered_piece = function
    | Forbidden line -> Gen.return line
    | Reading { program; words; _ } ->
        Gen.(map2 (fun words gap -> String.concat gap (program :: words)) (flatten_list (List.map quoted words)) spaced)
  in
  let rendered_joint = function
    | Then -> Gen.oneof_list [ "; "; ";"; " ; "; "\n"; "\n\n" ]
    | And -> Gen.oneof_list [ " && "; "&&"; " &&\n" ]
    | Or -> Gen.oneof_list [ " || "; "||" ]
    | Pipe -> Gen.oneof_list [ " | "; "|"; " |\n" ]
  in
  let rendered (first, rest) =
    Gen.(
      map3
        (fun first rest trailing -> first ^ String.concat "" (List.map (fun (joint, piece) -> joint ^ piece) rest) ^ trailing)
        (rendered_piece first)
        (flatten_list (List.map (fun (joint, piece) -> pair (rendered_joint joint) (rendered_piece piece)) rest))
        (oneof_list [ ""; "\n"; " " ]))
  in
  let joint = Gen.oneof_list [ Then; And; Or; Pipe ] in
  let command pieces = Gen.(pair pieces (list_size (int_range 0 3) (pair joint pieces))) in
  let mixed = command (Gen.oneof_list (reading @ forbidden)) in
  let print_command (first, rest) =
    let piece = function Reading { program; words; _ } -> String.concat " " (program :: words) | Forbidden line -> "FORBIDDEN " ^ line in
    String.concat " " (piece first :: List.map (fun (joint, next) -> (match joint with Then -> ";" | And -> "&&" | Or -> "||" | Pipe -> "|") ^ " " ^ piece next) rest)
  in
  let pieces (first, rest) = first :: List.map snd rest in
  let named = function Reading { named; _ } -> Some named | Forbidden _ -> None in
  let programs = function Shell_grant.Programs (first, rest) -> Some (List.map Shell_grant.Program.to_string (first :: rest)) | Exact _ -> None in
  let allowlist =
    [ "ls"; "cat"; "head"; "tail"; "grep"; "rg"; "find"; "wc"; "sort"; "uniq"; "diff"; "git status"; "git log"; "git diff"; "git show"; "git branch"; "pwd"; "echo"; "which"; "file"; "stat"; "tree"; "jq"; "sed"; "awk" ]
  in
  let noise = Gen.(string_size ~gen:(oneof_list [ 'c'; 'a'; 't'; ' '; '-'; ';'; '&'; '|'; '>'; '<'; '\''; '"'; '$'; '('; ')'; '`'; '\\'; '\n'; '#'; '{'; '}'; '*'; '='; 'r'; 'm'; '2'; 'l'; 's' ]) (int_range 0 40)) in
  Pbt.run
    [
      Test.make ~name:"D112 amended: a command with any part that is not a read-only program is never bound per program; one made only of them binds to exactly its programs"
        ~count:(Pbt.count 1000)
        ~print:(fun (command, text) -> print_command command ^ "\n  as " ^ String.escaped text)
        Gen.(bind mixed (fun command -> map (fun text -> (command, text)) (rendered command)))
        (fun (command, text) ->
          let expected = List.map named (pieces command) in
          match (programs (Shell_grant.of_command text), List.for_all Option.is_some expected) with
          | None, false -> true
          | Some _, false -> Test.fail_report "bound per program though it holds a part that is not a read-only program"
          | None, true -> Test.fail_report "made only of read-only programs, yet bound to the exact command"
          | Some given, true ->
              List.sort String.compare given = List.sort_uniq String.compare (List.filter_map Fun.id expected) || Test.fail_reportf "bound to %s" (String.concat ", " given));
      Test.make ~name:"D112 amended: an Always for cat never lets rm, a write or any other program through"
        ~count:(Pbt.count 1000)
        ~print:(fun (command, text) -> print_command command ^ "\n  as " ^ String.escaped text)
        Gen.(bind mixed (fun command -> map (fun text -> (command, text)) (rendered command)))
        (fun (command, text) ->
          let only_cat = List.for_all (fun piece -> named piece = Some "cat") (pieces command) in
          match (Shell_grant.covered ~granted:[ Shell_grant.of_command "cat a.ml" ] (Shell_grant.of_command text), only_cat) with
          | Some _, true | None, false -> true
          | Some _, false -> Test.fail_report "the Always for cat let it through"
          | None, true -> Test.fail_report "a read of cat alone still asks");
      Test.make ~name:"D112 amended: an Always for one exact command never answers a different command, and answers the same command however it is spaced or quoted"
        ~count:(Pbt.count 1000)
        ~print:(fun ((granted, _), (asked, _)) -> print_command granted ^ "\nthen " ^ print_command asked)
        Gen.(
          let parsed = command (oneof_list (reading @ List.map (fun line -> Forbidden line) parsed_forbidden)) in
          let with_text gen = bind gen (fun command -> map (fun text -> (command, text)) (rendered command)) in
          bind (with_text parsed) (fun (granted, text) ->
              map (fun asked -> ((granted, text), asked)) (oneof [ with_text (return granted); with_text parsed; with_text mixed ])))
        (fun ((granted, granted_text), (asked, asked_text)) ->
          match (Shell_grant.of_command granted_text, Shell_grant.covered ~granted:[ Shell_grant.of_command granted_text ] (Shell_grant.of_command asked_text)) with
          | Programs _, _ -> true
          | Exact _, Some _ -> asked = granted || Test.fail_report "the exact grant answered a different command"
          | Exact _, None -> asked <> granted || Test.fail_report "the same command spelled another way asked again");
      Test.make ~name:"D112 amended: a program grant is offered only for programs on the read-only list"
        ~count:(Pbt.count 1000) ~print:String.escaped
        Gen.(oneof [ noise; bind mixed rendered ])
        (fun text ->
          match programs (Shell_grant.of_command text) with
          | None -> true
          | Some given -> List.for_all (fun name -> List.mem name allowlist) given || Test.fail_reportf "offered %s" (String.concat ", " given));
      Test.make ~name:"D112 amended: a command read, printed and read again is the same command, and its binding does not change"
        ~count:(Pbt.count 1000) ~print:String.escaped
        Gen.(oneof [ noise; bind mixed rendered ])
        (fun text ->
          match Shell_grant.Command.parse text with
          | None -> true
          | Some command -> (
              let printed = Shell_grant.Command.to_string command in
              match Shell_grant.Command.parse printed with
              | None -> Test.fail_reportf "the printed %S does not read" printed
              | Some again ->
                  (again = command || Test.fail_reportf "printed %S reads as another command" printed)
                  && (Shell_grant.of_command printed = Shell_grant.of_command text || Test.fail_reportf "printed %S binds otherwise" printed)));
      (let words = List.map (String.concat " ") in
       let reads =
         [
           "gh pr view 418"; "gh pr diff 418 --name-only"; "gh pr checks 418"; "gh pr list -L 20 --state open --json number,title"; "gh issue view 7 --comments"; "gh run view 90211 --log-failed";
           "gh run list -w ci.yml"; "gh search prs --author me"; "gh repo view teaide/teaide"; "gh pr view https://github.com/teaide/teaide/pull/4"; "gh pr view 4 -R github.com/teaide/teaide";
           "gh api repos/a/b/pulls/4/comments"; "gh api -X GET search/issues -f q=bug"; "gh api --method=GET 'repos/a/b/pulls?state=all' --paginate -q '.[].number'"; "gh api user -H 'Accept: application/json'";
           "gh pr view 4 2>&1"; "gh pr view 4 2>/dev/null";
         ]
       and changes =
         [
           "gh pr comment 418 --body hi"; "gh pr merge 418"; "gh pr checkout 418"; "gh pr create --fill"; "gh issue close 7"; "gh run rerun 9"; "gh run download 9"; "gh workflow run ci.yml"; "gh release create v1";
           "gh repo delete a/b --yes"; "gh repo clone a/b"; "gh pr view 418 --web"; "gh pr view 418 -w"; "gh pr view 418 -cw"; "gh pr view https://example.com/a/b/pull/4"; "gh pr view 4 -R example.com/a/b";
           "gh pr view 4 --repo=example.com/a/b"; "gh pr view 4 -Rexample.com/a/b"; "gh pr view 4 -R git@example.com:a/b"; "gh api repos/a/b/issues -f title=x"; "gh api -X POST repos/a/b/issues"; "gh api -XDELETE repos/a/b";
           "gh api --method GET --method DELETE repos/a/b"; "gh api https://example.com/x"; "gh api x --hostname example.com"; "gh api x --input f"; "gh api -X GET x -F a=@f"; "gh api x -H 'X-HTTP-Method-Override: DELETE'"; "gh api graphql -f query=x";
         ]
       and harmless = [ "head -20"; "head -n 20"; "tail -5"; "wc -l"; "grep -i error"; "grep -A 3 'not ok'"; "jq -r '.[].title'"; "echo '---'"; "cd web" ]
       and foreign =
         [
           "rm x"; "cat .env"; "head .env"; "tail -n 5 .env"; "grep TOKEN .env"; "grep 5 .env"; "grep -r TOKEN"; "grep -f .env"; "grep -A 3 x .env"; "jq . secrets.json"; "jq -f x ."; "jq 'import \"a\" as $a; .'"; "wc --files0-from=x"; "sort x";
           "gh auth token"; "gh alias set x y"; "gh extension exec x"; "gh pr diff 4 >out.patch"; "gh pr view <x"; "GH_HOST=example.com gh pr view 4"; "head </etc/passwd"; "npm publish"; "sh -c 'gh pr view 4'"; "gh pr view $(cat x)"; "gh pr view 4 &"; "";
         ]
       in
       let kinds = List.concat [ List.map (fun line -> (`Reads, line)) reads; List.map (fun line -> (`Changes, line)) changes; List.map (fun line -> (`Harmless, line)) harmless; List.map (fun line -> (`Foreign, line)) foreign ] in
       Test.make ~name:"a line is remembered as reading GitHub only when every part of it reads GitHub or only sifts what gh printed" ~count:(Pbt.count 3000)
         ~print:(fun (first, rest) -> words [ [ snd first ]; List.map (fun (joint, (_, line)) -> joint ^ line) rest ] |> String.concat "")
         Gen.(
           let part = oneof [ map (fun line -> (`Reads, line)) (oneof_list reads); map (fun line -> (`Harmless, line)) (oneof_list harmless); oneof_list kinds ] in
           pair part (list_size (int_range 0 3) (pair (oneof_list [ " | "; " && "; "; "; " || "; "\n" ]) part)))
         (fun (first, rest) ->
           let line = String.concat "" (snd first :: List.map (fun (joint, (_, line)) -> joint ^ line) rest) in
           let parts = fst first :: List.map (fun (_, (kind, _)) -> kind) rest in
           let expected =
             match (List.mem `Foreign parts, List.mem `Changes parts, List.mem `Reads parts) with
             | true, _, _ | false, false, false -> None
             | false, true, _ -> Some Shell_grant.Github.May_change
             | false, false, true -> Some Shell_grant.Github.Reads
           in
           List.exists (fun (kind, line) -> kind = `Foreign && line = "") (first :: List.map snd rest)
           || Shell_grant.Github.of_command line = expected
           || Test.fail_reportf "%s" (match Shell_grant.Github.of_command line with None -> "taken for another command" | Some Reads -> "taken for reading" | Some May_change -> "taken for a change")));
      Test.make ~name:"no option added to a request of gh api makes it anything but GET and still a read" ~count:(Pbt.count 2000)
        ~print:(String.concat " ")
        Gen.(
          list_size (int_range 1 6)
            (oneof_list [ "-X"; "--method"; "GET"; "POST"; "-XPOST"; "-XGET"; "--method=PUT"; "--method=GET"; "-f"; "a=b"; "-fa=b"; "--raw-field=a=b"; "-F"; "--field"; "--input"; "x"; "-i"; "-q"; "--paginate"; "-H"; "accept:x"; "--"; "--hostname" ]))
        (fun words ->
          let rec sent method_ fields = function
            | [] -> (match (method_, fields) with Some given, _ -> given | None, `None -> "GET" | None, `Some -> "POST")
            | ("-X" | "--method") :: given :: rest -> sent (Some given) fields rest
            | ("-f" | "--raw-field" | "-F" | "--field" | "--input") :: _ :: rest -> sent method_ `Some rest
            | ("-q" | "-H" | "--hostname") :: _ :: rest -> sent method_ fields rest
            | ("-XPOST" | "-XGET") as given :: rest -> sent (Some (String.sub given 2 (String.length given - 2))) fields rest
            | ("--method=PUT" | "--method=GET") as given :: rest -> sent (Some (String.sub given 9 (String.length given - 9))) fields rest
            | ("-fa=b" | "--raw-field=a=b") :: rest -> sent method_ `Some rest
            | _ :: rest -> sent method_ fields rest
          in
          match Shell_grant.Github.of_command (String.concat " " ("gh" :: "api" :: words)) with
          | Some Reads -> sent None `None words = "GET" || Test.fail_reportf "a %s taken for reading" (sent None `None words)
          | Some May_change | None -> true);
    ]
