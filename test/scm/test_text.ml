let failures = ref 0

let check name ok =
  if not ok then incr failures;
  Printf.printf "%s  %s\n" (if ok then "ok  " else "FAIL") name

let () =
  let applied before after =
    let change = Lsp_text.changed (Lsp_text.of_string before) after in
    Lsp_text.apply (Lsp_text.of_string before)
      [ `Assoc [ ("range", Lsp_json.member "range" change); ("newText", Lsp_json.member "text" change) ] ]
  in
  let cases =
    [
      ("a line inserted at the top", "import a\n\nexport function cn() {}\n", "// shared buffer\nimport a\n\nexport function cn() {}\n");
      ("a line taken back", "// shared buffer\nimport a\nexport function cn() {}\n", "import a\nexport function cn() {}\n");
      ("an edit in the middle of a line", "let x = 1\nlet y = 2\n", "let x = 1\nlet why = 2\n");
      ("everything replaced", "abc", "xyz");
      ("from empty", "", "hello\nworld");
      ("to empty", "hello\nworld", "");
      ("non-ASCII around the edit", "const é = \"ж\"\n// 😀 here\n", "const é = \"жж\"\n// 😀 there\n");
      ("an edit after an astral character", "😀a\n", "😀b\n");
      ("repeated characters", "aaaa", "aaaaaa");
      ("carriage returns", "a\r\nb\r\n", "a\r\nc\r\nb\r\n");
    ]
  in
  List.iter (fun (name, before, after) -> check name (applied before after = after)) cases;
  let alphabet = [| "a"; "b"; "\n"; "é"; "😀"; "ж"; " " |] in
  let random_text () = String.concat "" (List.init (Random.int 12) (fun _ -> alphabet.(Random.int (Array.length alphabet)))) in
  Random.init 7;
  let mismatches =
    List.length (List.filter (fun _ -> let before = random_text () and after = random_text () in applied before after <> after) (List.init 2000 Fun.id))
  in
  check "2000 random edits with astral and multi-byte characters apply back exactly" (mismatches = 0);
  if !failures > 0 then exit 1
