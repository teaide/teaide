let failures = ref 0

let expect name expected actual =
  if expected = actual then Printf.printf "ok    %s\n" name
  else (
    incr failures;
    Printf.printf "FAIL  %s\n      expected %S\n      got      %S\n" name expected actual)

let parsed text = Result.map_error (function `Git _ -> "git error") (Git.Patch.parse text)

let () =
  let diff =
    String.concat "\n"
      [
        "diff --git a/a.txt b/a.txt";
        "index 3e1e1a6..9d8b8c4 100644";
        "--- a/a.txt";
        "+++ b/a.txt";
        "@@ -1,3 +1,3 @@";
        "-one";
        "+ONE";
        " two";
        " three";
        "@@ -9 +9,2 @@ eight";
        "-nine";
        "\\ No newline at end of file";
        "+NINE";
        "+ten";
        "";
      ]
  in
  let kinds (hunk : Git.Hunk.t) =
    String.concat ""
      (List.map
         (fun (line : Git.Hunk.line) ->
           match (line.kind, line.ending) with
           | Context, Newline -> " "
           | Added, Newline -> "+"
           | Removed, Newline -> "-"
           | Context, Unterminated -> "_"
           | Added, Unterminated -> "p"
           | Removed, Unterminated -> "m")
         hunk.lines)
  in
  match parsed diff with
  | Error reason ->
      incr failures;
      print_endline ("FAIL  parse: " ^ reason)
  | Ok patch ->
      expect "the head is the lines before the first hunk" "diff --git a/a.txt b/a.txt|index 3e1e1a6..9d8b8c4 100644|--- a/a.txt|+++ b/a.txt"
        (String.concat "|" patch.head);
      expect "two hunks" "2" (string_of_int (List.length patch.hunks));
      (match patch.hunks with
      | [ first; second ] ->
          expect "ranges of a full header" "1,3 1,3" (Printf.sprintf "%d,%d %d,%d" first.before.start first.before.count first.after.start first.after.count);
          expect "an omitted count is one" "9,1 9,2" (Printf.sprintf "%d,%d %d,%d" second.before.start second.before.count second.after.start second.after.count);
          expect "line kinds" "-+  " (kinds first);
          expect "the no-newline marker ends the line before it" "m++" (kinds second);
          expect "the header keeps its section text" "@@ -9 +9,2 @@ eight" second.header;
          expect "line text drops the sign" "ONE" (List.nth first.lines 1).text
      | _ -> ());
      expect "a patch of the first hunk"
        (String.concat "\n" [ "diff --git a/a.txt b/a.txt"; "index 3e1e1a6..9d8b8c4 100644"; "--- a/a.txt"; "+++ b/a.txt"; "@@ -1,3 +1,3 @@"; "-one"; "+ONE"; " two"; " three"; "" ])
        (Option.fold ~none:"" ~some:snd (Git.Patch.only patch 0));
      expect "a patch of the second hunk keeps the no-newline marker"
        (String.concat "\n"
           [ "diff --git a/a.txt b/a.txt"; "index 3e1e1a6..9d8b8c4 100644"; "--- a/a.txt"; "+++ b/a.txt"; "@@ -9 +9,2 @@ eight"; "-nine"; "\\ No newline at end of file"; "+NINE"; "+ten"; "" ])
        (Option.fold ~none:"" ~some:snd (Git.Patch.only patch 1));
      expect "no patch past the last hunk" "none" (Option.fold ~none:"none" ~some:snd (Git.Patch.only patch 2));
      expect "no patch before the first hunk" "none" (Option.fold ~none:"none" ~some:snd (Git.Patch.only patch (-1)));
      expect "the JSON of a hunk"
        {|{"index":0,"header":"@@ -1,3 +1,3 @@","oldStart":1,"oldLines":3,"newStart":1,"newLines":3,"lines":[{"kind":"removed","text":"one"},{"kind":"added","text":"ONE"},{"kind":"context","text":"two"},{"kind":"context","text":"three"}]}|}
        (Yojson.Basic.to_string (Git.Hunk.numbered_to_json (Git.Hunk.numbered 0 (List.hd patch.hunks))))

let () =
  expect "an empty diff has no hunks" "0" (Result.fold ~ok:(fun (patch : Git.Patch.t) -> string_of_int (List.length patch.hunks)) ~error:Fun.id (parsed ""));
  expect "a broken hunk header is refused" "git error" (Result.fold ~ok:(fun _ -> "parsed") ~error:Fun.id (parsed "--- a/x\n+++ b/x\n@@ -a +b @@\n"))

let () =
  let root = Filename.temp_dir "teaide-hunks" "" in
  let shell command = ignore (Sys.command (Printf.sprintf "cd %s && %s" (Filename.quote root) command)) in
  let write name text = Out_channel.with_open_bin (Filename.concat root name) (fun channel -> Out_channel.output_string channel text) in
  let numbers top = String.concat "" (List.init top (fun i -> string_of_int (i + 1) ^ "\n")) in
  let tools = Git.tools root in
  let call name arguments =
    Option.fold ~none:(Error "no such tool")
      ~some:(fun (tool : Tool.t) -> Result.map_error (fun (failure : Tool.failure) -> failure.code) (tool.run arguments))
      (List.find_opt (fun (tool : Tool.t) -> tool.name = name) tools)
  in
  let read arguments = Result.fold ~ok:String.trim ~error:(fun _ -> "error") (Git.run root arguments) in
  let staged () = read [ "diff"; "--cached"; "--name-only" ] in
  let worktree () = In_channel.with_open_bin (Filename.concat root "n.txt") In_channel.input_all in
  shell "git init -q -b main && git config user.name T && git config user.email t@example.com";
  write "n.txt" (numbers 20);
  shell "git add -A && git commit -qm base";
  write "n.txt" (String.concat "" [ "ONE\n"; String.concat "" (List.init 18 (fun i -> string_of_int (i + 2) ^ "\n")); "TWENTY\n" ]);
  let at index = `Assoc [ ("path", `String "n.txt"); ("index", `Int index) ] in
  expect "staging the second hunk" "ok" (Result.fold ~ok:(fun _ -> "ok") ~error:Fun.id (call "git_stage_hunk" (at 1)));
  expect "only the second hunk is staged" "@@ -20 +20 @@"
    (Option.value ~default:"none" (List.find_opt (String.starts_with ~prefix:"@@") (String.split_on_char '\n' (read [ "diff"; "--cached"; "-U0" ]))));
  expect "a stale header is refused" "stale_hunk"
    (Result.fold ~ok:(fun _ -> "applied") ~error:Fun.id (call "git_stage_hunk" (`Assoc [ ("path", `String "n.txt"); ("index", `Int 0); ("header", `String "@@ -5 +5 @@") ])));
  expect "unstaging it empties the index" "" (Result.fold ~ok:(fun _ -> staged ()) ~error:Fun.id (call "git_unstage_hunk" (at 0)));
  expect "discarding the first hunk restores line one" "1" (Result.fold ~ok:(fun _ -> List.hd (String.split_on_char '\n' (worktree ()))) ~error:Fun.id (call "git_discard_hunk" (at 0)));
  expect "the other hunk stays in the working tree" "TWENTY" (List.nth (String.split_on_char '\n' (worktree ())) 19);
  expect "a hunk past the end is refused" "no_hunk" (Result.fold ~ok:(fun _ -> "applied") ~error:Fun.id (call "git_stage_hunk" (at 3)));
  shell (Printf.sprintf "rm -rf %s" (Filename.quote root))

let () = if !failures > 0 then exit 1
