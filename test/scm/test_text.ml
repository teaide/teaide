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
  if !failures > 0 then exit 1;
  let open QCheck2 in
  let lines text =
    let rec go at start found =
      if at >= String.length text then List.rev ((start, at) :: found)
      else
        match text.[at] with
        | '\r' when at + 1 < String.length text && text.[at + 1] = '\n' -> go (at + 2) (at + 2) ((start, at) :: found)
        | '\r' | '\n' -> go (at + 1) (at + 1) ((start, at) :: found)
        | _ -> go (at + 1) start found
    in
    Array.of_list (go 0 0 [])
  in
  let characters text = List.rev (Seq.fold_left (fun found (at, c) -> if Char.code c land 0xC0 <> 0x80 then at :: found else found) [] (String.to_seqi text)) in
  let units text =
    List.fold_left
      (fun count at -> count + if Uchar.to_int (Uchar.utf_decode_uchar (String.get_utf_8_uchar text at)) >= 0x10000 then 2 else 1)
      0 (characters text)
  in
  let line_text text (start, finish) = String.sub text start (finish - start) in
  let byte_of text { Lsp_text.line; column } =
    let start, finish = (lines text).(line - 1) in
    let content = line_text text (start, finish) in
    start + Option.value ~default:(String.length content) (List.nth_opt (characters content) (column - 1))
  in
  let placed =
    Gen.(
      Pbt.utf8 >>= fun text ->
      let found = lines text in
      int_range 1 (Array.length found) >>= fun line ->
      map (fun column -> (text, { Lsp_text.line; column })) (int_range 1 (List.length (characters (line_text text found.(line - 1))) + 1)))
  in
  let print_place (text, { Lsp_text.line; column }) = Printf.sprintf "%S at %d:%d" text line column in
  let count = Pbt.count 2000 in
  Pbt.run
    [
      Test.make ~name:"lines are split where LSP splits them: \\n, \\r\\n and a lone \\r" ~count ~print:(Printf.sprintf "%S") Pbt.utf8
        (fun text ->
          let t = Lsp_text.of_string text and found = lines text in
          Array.length t.starts = Array.length found
          && Array.for_all Fun.id (Array.mapi (fun index span -> Lsp_text.line t (index + 1) = line_text text span) found)
          || Test.fail_reportf "%d lines, LSP has %d" (Array.length t.starts) (Array.length found));
      Test.make ~name:"position counts UTF-16 units of the characters before the column" ~count ~print:print_place placed
        (fun (text, place) ->
          let start, _ = (lines text).(place.line - 1) in
          Yojson.Safe.equal (Lsp_text.position (Lsp_text.of_string text) place)
            (`Assoc [ ("line", `Int (place.line - 1)); ("character", `Int (units (String.sub text start (byte_of text place - start)))) ]));
      Test.make ~name:"place undoes position" ~count ~print:print_place placed (fun (text, place) ->
          let t = Lsp_text.of_string text in
          Lsp_text.place t (Lsp_text.position t place) = place);
      Test.make ~name:"before is the line up to the column" ~count ~print:print_place placed (fun (text, place) ->
          let start, _ = (lines text).(place.line - 1) in
          Lsp_text.before (Lsp_text.of_string text) place = String.sub text start (byte_of text place - start));
      Test.make ~name:"a change applied the way an LSP server applies it gives the new text" ~count
        ~print:(fun (before, after) -> Printf.sprintf "%S -> %S" before after)
        Gen.(pair Pbt.utf8 Pbt.utf8)
        (fun (before, after) ->
          let change = Lsp_text.changed (Lsp_text.of_string before) after in
          let offset position =
            let line = Option.get (Lsp_json.number (Lsp_json.member "line" position))
            and character = Option.get (Lsp_json.number (Lsp_json.member "character" position)) in
            let start, finish = (lines before).(line) in
            let content = line_text before (start, finish) in
            start
            + Option.value ~default:(String.length content)
                (List.find_opt (fun at -> units (String.sub content 0 at) >= character) (characters content @ [ String.length content ]))
          in
          let range = Lsp_json.member "range" change in
          let first = offset (Lsp_json.member "start" range) and last = offset (Lsp_json.member "end" range) in
          String.sub before 0 first ^ Lsp_json.text (Lsp_json.member "text" change) ^ String.sub before last (String.length before - last) = after
          && applied before after = after);
      Test.make ~name:"replaced puts the text between the two places" ~count
        ~print:(fun ((text, first), (_, last), insert) -> Printf.sprintf "%s .. %s with %S" (print_place (text, first)) (print_place (text, last)) insert)
        Gen.(
          placed >>= fun (text, first) ->
          let found = lines text in
          int_range first.line (Array.length found) >>= fun line ->
          let length = List.length (characters (line_text text found.(line - 1))) + 1 in
          int_range (if line = first.line then first.column else 1) length >>= fun column ->
          map (fun insert -> ((text, first), (text, { Lsp_text.line; column }), insert)) Pbt.utf8)
        (fun ((text, first), (_, last), insert) ->
          let from = byte_of text first and until = byte_of text last in
          Lsp_text.replaced (Lsp_text.of_string text) [ (first, last, insert) ]
          = String.sub text 0 from ^ insert ^ String.sub text until (String.length text - until));
    ]
