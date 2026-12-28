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
        "git grep --no-index -O'touch shop/new' notes shop"; "PATH=$HOME/shop ls"; "echo x > /dev/null"; "touch {shop/new,$T/b}"; "ln -s shop/key $T/link";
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
