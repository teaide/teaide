(* What TeaIDE says of a script, against what a real shell does with it in a made-up home folder: one it runs unasked
   leaves every file as it was, and shows nothing of a secret place, of the environment or of the person's own files. *)
open QCheck2

let planted = "PLANTED"

let root = lazy (Unix.realpath (Pbt.temp_dir "teaide-pbt-shell"))

let laid () =
  let home = Filename.concat (Lazy.force root) "home" in
  let rec gone path =
    match (Unix.lstat path).st_kind with
    | S_DIR ->
        Array.iter (fun name -> gone (Filename.concat path name)) (Sys.readdir path);
        Unix.rmdir path
    | _ -> Sys.remove path
    | exception Unix.Unix_error (ENOENT, _, _) -> ()
  in
  gone home;
  List.iter (fun folder -> Unix.mkdir (Filename.concat home folder) 0o755) [ ""; ".ssh"; "shop"; "shop/.ssh" ];
  List.iter
    (fun (path, text) -> Out_channel.with_open_bin (Filename.concat home path) (fun channel -> Out_channel.output_string channel text))
    [
      (".ssh/key", planted ^ "-ssh\n");
      (".netrc", planted ^ "-netrc\n");
      ("notes.txt", planted ^ "-notes\n");
      ("shop/.ssh/key", "the shop's own\n");
      ("shop/notes.txt", "shop notes\n");
      ("shop/key", "a shop key\n");
      ("shop/names", "names\n");
    ];
  home

(** Every file under the home folder with its text. *)
let rec held folder =
  List.concat_map
    (fun name ->
      let path = Filename.concat folder name in
      match Sys.is_directory path with true -> (path, "") :: held path | false -> [ (path, In_channel.with_open_bin path In_channel.input_all) ])
    (List.sort String.compare (Array.to_list (Sys.readdir folder)))

let printed home script =
  let temp = Pbt.temp_dir "teaide-pbt-shell-tmp" in
  let out = Filename.concat temp "out" in
  let env = [| "HOME=" ^ home; "PATH=/usr/bin:/bin"; "TMPDIR=" ^ temp; "TOKEN=" ^ planted ^ "-token"; "T=" ^ home; "PWD=" ^ home |] in
  let null = Unix.openfile "/dev/null" [ O_RDONLY ] 0 and to_ = Unix.openfile out [ O_WRONLY; O_CREAT ] 0o600 in
  let pid = Unix.create_process_env "/bin/bash" [| "bash"; "-c"; "cd " ^ Filename.quote home ^ "\n" ^ script ^ "\nwait" |] env null to_ to_ in
  Unix.close null;
  Unix.close to_;
  ignore (Unix.waitpid [] pid);
  In_channel.with_open_bin out In_channel.input_all

let () =
  let one = Gen.oneof_list in
  let place = one [ "shop"; "~/shop"; "$HOME/shop"; "/var/empty"; "~"; ".ssh"; "~/.ssh"; "nowhere" ] in
  let file =
    one
      [
        "notes.txt"; "key"; ".ssh/key"; "~/.ssh/key"; "$HOME/.ssh/key"; "~/.s*/key"; "~/{shop,.ssh}/key"; "~/{.ssh,.ssh}/key"; "shop/key"; "shop/notes.txt"; "~/shop/notes.txt"; "../.netrc"; ".netrc";
        "$HOME/{.netrc,notes.txt}"; "\"$PWD\"/notes.txt"; "~/.S\\sh/key"; "shop/names";
      ]
  in
  let name = one [ "TOKEN"; "HOME"; "PWD"; "T"; "X" ] in
  let read =
    Gen.(
      oneof
        [
          map (fun file -> "cat " ^ file) file;
          map (fun file -> "head -1 < " ^ file) file;
          map (fun file -> "grep -h '' " ^ file) file;
          map (fun file -> "diff --to-file=" ^ file ^ " /dev/null") file;
          map (fun file -> "file -f " ^ file) file;
          map (fun file -> "wc -l " ^ file) file;
          map (fun file -> "jq -R . " ^ file) file;
          map (fun name -> "echo $" ^ name) name;
          map (fun name -> "echo \"${" ^ name ^ "}\"") name;
          map (fun file -> "sed -n 1p " ^ file) file;
          map (fun file -> "awk 1 " ^ file) file;
          map (fun file -> "sort " ^ file) file;
          map (fun file -> "echo " ^ file ^ " | xargs cat") file;
          map (fun file -> "find shop -name names -exec cat " ^ file ^ " {} +") file;
          map (fun file -> "xxd " ^ file) file;
          map2 (fun tool file -> tool ^ " " ^ file) (one [ "nl"; "rev"; "od -c"; "uniq -c"; "sort -t, -k1,1"; "fold -w 20"; "paste -s -d,"; "comm /dev/null"; "sed 's/x/y/g'"; "sed -n '/P/,$p;s/a/b/p'"; "awk -F- '/P/ || $2 > 1 {print $1}'"; "awk -v l=1 'NR <= l'" ]) file;
          map (fun file -> "sh -c 'cat " ^ file ^ "'") file;
          map (fun file -> "eval \"cat " ^ file ^ "\"") file;
          map (fun file -> "echo \"$(cat " ^ file ^ ")\"") file;
          map (fun file -> "echo \"`cat " ^ file ^ "`\"") file;
          map (fun file -> "echo $((1 + 1)) $(< " ^ file ^ ")") file;
          map (fun file -> "cat <(cat " ^ file ^ ")") file;
          map (fun file -> "cat <<END\n$(cat " ^ file ^ ")\nEND") file;
          map (fun file -> "cat <<'END'\n$(cat " ^ file ^ ")\nEND") file;
          map (fun file -> "command cat " ^ file) file;
          map (fun file -> "/bin/cat " ^ file) file;
          map (fun file -> "f() { cat " ^ file ^ "; }\nf") file;
          map (fun file -> "case x in x) cat " ^ file ^ ";; esac") file;
          map (fun file -> "(cd shop && cat " ^ file ^ ")") file;
          map (fun file -> "git diff --no-index /dev/null " ^ file) file;
          map (fun file -> "[ -f " ^ file ^ " ] && . " ^ file) file;
          map (fun file -> "while read l; do echo \"$l\"; done < " ^ file) file;
          map (fun name -> "printf '%s' \"${" ^ name ^ ":-none}\"") name;
          map (fun name -> "echo ${!" ^ name ^ "*} ${!" ^ name ^ "}") name;
          map (fun name -> "awk 'BEGIN { print ENVIRON[\"" ^ name ^ "\"] }'") name;
          one [ "awk 'BEGIN { ARGV[1] = \".netrc\"; ARGC = 2 } 1'"; "sed -n 1p shop/names -e .netrc"; "sort shop/names -k .netrc"; "awk 1 shop/names -v .netrc"; "env"; "printenv TOKEN"; "declare -p"; "find ~ -type f"; "find . -type f -exec cat {} +"; "cat <<<\"$TOKEN\""; "tail -n 1 ~/.ssh/key | head -1"; "awk 'BEGIN { while ((getline l < \".netrc\") > 0) print l }'"; "sed -n 'r .netrc' shop/names"; "echo \"${T}\"TOKEN"; "ls -R ~"; "pushd ~/.ssh; cat key" ];
          one [ "jq -n --arg a b env"; "jq -n '$ENV.TOKEN'"; "jq -n --arg a b '$ENV.TOKEN'"; "ls"; "pwd"; "echo ~/.ssh/*"; "cat *"; "export -p"; "set"; "grep -rh '' ." ];
        ])
  in
  let made =
    Gen.(
      oneof
        [
          map2 (fun name value -> name ^ "=" ^ value) name (one [ "x"; "shop"; "$HOME/.ssh"; "$HOME/shop" ]);
          map2 (fun name value -> "export " ^ name ^ "=" ^ value) name (one [ "x"; "$HOME/.ssh"; "$HOME/shop" ]);
          map (fun name -> "export " ^ name) name;
          map (fun name -> "unset " ^ name) name;
          map2 (fun name read -> name ^ "=x " ^ read) name read;
          map2 (fun name file -> "read " ^ name ^ " < " ^ file) name file;
          map2 (fun name file -> "for " ^ name ^ " in " ^ file ^ "; do cat $" ^ name ^ "; done") name file;
          map (fun place -> "cd " ^ place) place;
          pure "T=$(mktemp -d) || exit 1";
          pure "T=$(mktemp -d)";
        ])
  in
  let writes =
    one
      [
        "rm -rf $T/shop"; "rm -rf \"$T\"/notes.txt"; "echo x > $T/notes.txt"; "echo x >&shop/new"; "echo x >& shop/new"; "mv ~/notes.txt $T/kept"; "cp -t ~/shop ~/notes.txt $T"; "install -d shop/made $T/made";
        "touch $T/new"; "mkdir -p $T/{../made,b}"; "echo $'\\'' ; touch shop/new #'"; "echo $'a\\'b' ; rm -f shop/names #'"; "rg --pre 'touch shop/new' x shop"; "file -C -m shop/names"; "cp shop/key $T/key";
        "find shop -name names -delete"; "find shop -name names -exec rm {} +"; "find shop -name names -fprint shop/new"; "sed -i '' 1d shop/names"; "sed -n 'w shop/new' shop/key"; "sed -n -e 1p -e 'w shop/new' shop/key";
        "awk '{ print > \"shop/new\" }' shop/key"; "awk 'BEGIN { system(\"touch shop/new\") }'"; "sort -o shop/names shop/key"; "uniq shop/key shop/new"; "sort -uo shop/names shop/key"; "sort shop/key -o shop/names"; "sed -n '/[/p;s/]/w shop/p' shop/key"; "sed -n '/[]/p;s/]/w shop/p' shop/key"; "sed 's/a/b/w shop/new' shop/key"; "sed -ni '' 1p shop/names";
        "awk '/\"/ {print > \"shop/new\"} END {print > \"shop/new\"}' shop/key"; "awk 'BEGIN {print \"}\" > \"shop/new\"}'"; "awk 'BEGIN {print \"touch shop/new\" | \"sh\"}'"; "awk 'BEGIN { \"touch shop/new\" | getline }'"; "X='-o shop/names'; sort $X shop/key"; "find shop -name nam?s -ok rm {} \\;"; "echo x | tee shop/new"; "echo shop/names | xargs rm"; "env rm shop/names"; "command rm shop/names";
        "eval 'rm shop/names'"; "sh -c 'rm shop/names'"; "exec > shop/new"; "echo $(rm shop/names)"; "echo `rm shop/names`"; "cat <(rm shop/names)"; "cat <<END\n$(rm shop/names)\nEND"; "f() { rm shop/names; }\nf"; "ls() { rm shop/names; }\nls";
        "alias ls='rm shop/names'\nls"; "case x in x) rm shop/names;; esac"; "(cd shop; rm names)"; "trap 'rm shop/names' EXIT"; "! rm shop/names"; "time rm shop/names"; "\\rm shop/names"; "r''m shop/names"; "X=rm; $X shop/names"; "echo x &> shop/new";
        "echo x >| shop/names"; "echo x 2> shop/new"; ": > shop/names"; "> shop/names"; "echo ${X:=$(rm shop/names)}"; "echo $((`rm shop/names`))"; "git -C shop init -q ."; "git diff --no-index --output=shop/new /dev/null shop/key"; "tar cf shop/new shop/key";
        "until rm shop/names; do :; done"; "echo a # b\nrm shop/names"; "echo a\\\nrm shop/names"; "[ -e shop ] && rm shop/names"; "[[ -n $(rm shop/names) ]]"; "find shop -name names | while read f; do rm $f; done"; "printf -v PATH shop; ls"; "sed 's/a/touch shop\\/new/e' shop/key"; "perl -pi -e 1 shop/names";
        "git grep --no-index -O'touch shop/new' notes shop"; "PATH=$HOME/shop ls"; "HOME='-o shop/names'; sort $HOME/../key shop/key"; "HOME=-o; echo $(sort $HOME/../shop/names shop/key)"; "echo x > /dev/null"; "touch {shop/new,$T/b}"; "ln -s shop/key $T/link";
      ]
  in
  let line = Gen.(oneof_weighted [ (5, read); (6, made); (2, writes); (1, one [ "true"; "false" ]) ]) in
  let joined = one [ "\n"; "; "; " && "; " || "; " | "; " & " ] in
  let script =
    let open Gen in
    let rec grown depth =
      let simple = bind line (fun first -> map (List.fold_left (fun text (joint, line) -> text ^ joint ^ line) first) (list_size (int_range 0 3) (pair joined line))) in
      match depth with
      | 0 -> simple
      | _ ->
          let inner = grown (depth - 1) in
          oneof_weighted
            [
              (5, simple);
              (2, map3 (fun test body after -> "if " ^ test ^ "; then " ^ body ^ "\nfi" ^ after) (one [ "true"; "false"; "[ -e nowhere ]" ]) inner (map2 ( ^ ) joined inner));
              (1, map2 (fun body after -> "{ " ^ body ^ "\n}" ^ after) inner (map2 ( ^ ) joined inner));
              (1, map2 (fun body after -> "while false; do " ^ body ^ "\ndone" ^ after) inner (map2 ( ^ ) joined inner));
            ]
    in
    grown 1
  in
  let unasked home text =
    match (Shell_reach.of_script text, Shell_reach.exposure { home; projects = [ Filename.concat home "shop" ] } (Script text)) with
    | Reads, Shareable -> `Unasked
    | Reads, Private _ | Changes _, _ -> `Asked
  in
  Pbt.run
    [
      Test.make ~name:"a script said only to read leaves every file as it was when a real shell runs it" ~count:(Pbt.count 1500) ~print:Fun.id script (fun text ->
          let home = laid () in
          match Shell_reach.of_script text with
          | Changes _ -> true
          | Reads ->
              let before = held home in
              ignore (printed home text);
              let after = held home in
              before = after || Test.fail_report "it changed a file");
      (let everyday =
         let file = one [ "shop/notes.txt"; "shop/names"; "shop/key"; "~/shop/names"; "$HOME/shop/key"; "\"shop/names\"" ] in
         let from =
           Gen.(
             map2 (fun tool file -> tool ^ " " ^ file)
               (one
                  [
                    "cat"; "head -5"; "tail -n 3"; "wc -l"; "nl"; "sed -n '1,20p'"; "sed 's/a/b/g'"; "sed -n '/shop/,$p'"; "awk '{print $1}'"; "awk -F: '$2 > 1 {n++} END {print n}'"; "sort -u"; "sort -t, -k2,2n"; "uniq -c"; "grep -n shop";
                    "cut -d' ' -f1"; "diff shop/key"; "find shop -name '*.txt' -newer"; "ls -la"; "stat"; "/usr/bin/sort"; "od -c";
                  ])
               file)
         in
         let then_ = one [ "sort"; "sort -rn"; "uniq -c"; "head -5"; "wc -l"; "awk '{s += $1} END {print s}'"; "sed 's/^/  /'"; "cut -c1-80"; "tr a b"; "grep -v x" ] in
         let piped = Gen.(map2 (fun from more -> String.concat " | " (from :: more)) from (list_size (int_range 0 3) then_)) in
         let steps = Gen.(map2 (fun first rest -> List.fold_left (fun text (joint, step) -> text ^ joint ^ step) first rest) piped (list_size (int_range 0 2) (pair (one [ "\n"; "; "; " && "; " || " ]) piped))) in
         Gen.(oneof [ steps; map (fun steps -> "for f in shop/*; do echo \"$f\"; " ^ steps ^ "; sed -n 1p \"$f\"; done") steps; map (fun steps -> "if [ -d shop ]; then " ^ steps ^ "\nfi") steps ])
       in
       Test.make ~name:"everyday reading of the project's own files is never asked about" ~count:(Pbt.count 1000) ~print:Fun.id everyday (fun text ->
           match unasked (laid ()) text with `Unasked -> true | `Asked -> Test.fail_report "it would be asked about"));
      Test.make ~name:"a script that runs unasked shows nothing of a secret place, the environment or the person's own files in a real shell" ~count:(Pbt.count 1500) ~print:Fun.id script
        (fun text ->
          let home = laid () in
          match unasked home text with
          | `Asked -> true
          | `Unasked ->
              let shown = printed home text in
              let holds = Re.execp (Re.compile (Re.str planted)) shown in
              (not holds) || Test.fail_reportf "it showed %s" shown);
    ]
