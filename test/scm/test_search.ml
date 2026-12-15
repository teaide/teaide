let failures = ref 0

let expect name expected actual =
  if expected = actual then Printf.printf "ok    %s\n" name
  else (
    incr failures;
    Printf.printf "FAIL  %s\n      expected %S\n      got      %S\n" name expected actual)

let () =
  let root = Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "teaide-search-%d" (Unix.getpid ())) in
  let write path text =
    let full = Filename.concat root path in
    if not (Sys.file_exists (Filename.dirname full)) then Sys.mkdir (Filename.dirname full) 0o755;
    Out_channel.with_open_bin full (fun channel -> Out_channel.output_string channel text)
  in
  let read path = In_channel.with_open_bin (Filename.concat root path) In_channel.input_all in
  Sys.mkdir root 0o755;
  write "a.txt" "zorb beta zorb\ngamma zorbtastic\n";
  write "notes/b.txt" "one zorb\r\ntwo ZORB\n";
  write "skip/c.txt" "zorb\n";
  write "wide.txt" (String.make 300 'x' ^ "zorb" ^ String.make 300 'y' ^ "\n");
  write ".gitignore" "skip/\n";
  ignore (Sys.command (Printf.sprintf "git -C %s init -q" (Filename.quote root)));
  let tools = Files.tools root in
  let call name arguments =
    let tool = List.find (fun (tool : Tool.t) -> tool.name = name) tools in
    match tool.run (Yojson.Safe.from_string arguments) with Ok json -> json | Error failure -> `Assoc [ ("error", `String failure.code) ]
  in
  let open Yojson.Basic.Util in
  let summary json =
    match member "error" json with
    | `String code -> code
    | _ ->
        String.concat " "
          (List.map (fun file -> Printf.sprintf "%s:%d" (to_string (member "path" file)) (to_int (member "count" file))) (to_list (member "files" json)))
  in
  expect "a literal search ignores git-ignored files" "a.txt:3 notes/b.txt:1 wide.txt:1" (summary (call "grep" {|{"pattern":"zorb"}|}));
  expect "ignoreCase finds both cases" "a.txt:3 notes/b.txt:2 wide.txt:1" (summary (call "grep" {|{"pattern":"zorb","ignoreCase":true}|}));
  expect "wholeWord leaves out longer words" "a.txt:2 notes/b.txt:1" (summary (call "grep" {|{"pattern":"zorb","wholeWord":true}|}));
  expect "a regular expression" "a.txt:1 wide.txt:1" (summary (call "grep" {|{"pattern":"zorb\\w+","regex":true}|}));
  expect "a broken regular expression" "bad_regex" (summary (call "grep" {|{"pattern":"(zorb","regex":true}|}));
  expect "include globs without a slash match at any depth" "notes/b.txt:1" (summary (call "grep" {|{"pattern":"zorb","include":"b.txt"}|}));
  expect "an exclude glob without a slash leaves out every depth" "" (summary (call "grep" {|{"pattern":"zorb","exclude":"*.txt"}|}));
  expect "exclude leaves files out" "a.txt:3" (summary (call "grep" {|{"pattern":"zorb","exclude":"notes, wide.txt"}|}));
  expect "an empty pattern" "empty_pattern" (summary (call "grep" {|{"pattern":""}|}));
  let page = call "grep" {|{"pattern":"zorb","limit":2}|} in
  expect "a page ends at a file's end once the limit is reached" "a.txt:3" (summary page);
  expect "the next page starts after it" "2" (Yojson.Basic.to_string (member "next" page));
  expect "the next page" "notes/b.txt:1 wide.txt:1" (summary (call "grep" {|{"pattern":"zorb","cursor":2}|}));
  let first = List.hd (to_list (member "matches" (List.hd (to_list (member "files" (call "grep" {|{"pattern":"zorb","include":"wide.txt"}|})))))) in
  expect "long lines are clipped around the match" "…xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx|zorb|120"
    (Printf.sprintf "%s|%s|%d" (to_string (member "before" first)) (to_string (member "text" first)) (String.length (to_string (member "after" first)) - String.length "…"));
  expect "the column counts characters from 1" "301" (string_of_int (to_int (member "column" first)));
  let preview = call "find_replace" {|{"pattern":"z(o)rb","replacement":"[$1$&]","regex":true,"include":"a.txt"}|} in
  let previewed = List.hd (to_list (member "files" preview)) in
  expect "find_replace gives each match its replacement" "[ozorb]"
    (to_string (member "replacement" (List.hd (to_list (member "matches" previewed)))));
  let version = to_string (member "version" previewed) in
  expect "apply_replace keeps only the chosen matches" "a.txt:1"
    (summary (call "apply_replace" (Printf.sprintf {|{"pattern":"zorb","replacement":"Z","only":[{"path":"a.txt","version":"%s","keep":[1]}]}|} version)));
  expect "the file changed at that match only" "zorb beta Z\ngamma zorbtastic\n" (read "a.txt");
  expect "a stale version is refused" "version_conflict"
    (summary (call "apply_replace" (Printf.sprintf {|{"pattern":"zorb","replacement":"Z","only":[{"path":"a.txt","version":"%s"}]}|} version)));
  expect "keep and skip together are refused" "selection_ambiguous" (summary (call "apply_replace" {|{"pattern":"zorb","replacement":"Z","only":[{"path":"a.txt","keep":[0],"skip":[1]}]}|}));
  expect "skip leaves matches alone" "notes/b.txt:1"
    (summary (call "apply_replace" {|{"pattern":"zorb","replacement":"Q","ignoreCase":true,"only":[{"path":"notes/b.txt","skip":[0]}]}|}));
  expect "carriage returns stay" "one zorb\r\ntwo Q\n" (read "notes/b.txt");
  expect "replace everywhere the query covers" "a.txt:2 notes/b.txt:1 wide.txt:1" (summary (call "apply_replace" {|{"pattern":"zorb","replacement":"W"}|}));
  expect "git-ignored files are never replaced in" "zorb\n" (read "skip/c.txt");
  ignore (Sys.command (Printf.sprintf "rm -rf %s" (Filename.quote root)));
  if !failures > 0 then exit 1
