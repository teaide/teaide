let failures = ref 0

(** What reaches the core for one document, in the order it arrives. *)
type arrival =
  | Typed of int * string  (** An editor's buffer at this stamp. *)
  | Read of string  (** The file on disk. *)
  | Let_go of int  (** The editor let go at this stamp. *)
  | Reviewed of string  (** A change under review asked about once. *)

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
  let arrived arrivals =
    let checked (held, ok) step =
      let fits =
        match (held, step) with
        | None, Lsp_document.Opened opened -> opened.version = 1
        | Some (held : Lsp_document.t), Lsp_document.Changed { before; after } -> before == held.text && after.version = held.version + 1
        | Some held, Kept kept -> kept.version = held.version && kept.text == held.text
        | None, (Changed _ | Kept _) | Some _, Opened _ -> false
      in
      (Some (Lsp_document.held step), ok && fits)
    in
    List.fold_left
      (fun ((held, ok) as state) arrival ->
        match arrival with
        | Typed (stamp, text) -> checked state (Lsp_document.step held (Stamped stamp) text)
        | Read text -> checked state (Lsp_document.step held Unstamped text)
        | Let_go stamp -> ( match Lsp_document.release held stamp with Closed -> (None, ok) | Untouched -> state)
        | Reviewed text -> checked state (Lsp_document.step held Reviewing text))
      (None, true) arrivals
  in
  let newest arrivals =
    Option.map snd
      (List.fold_left
         (fun newest arrival ->
           match arrival with
           | Typed (stamp, text) when Option.fold ~none:true ~some:(fun (best, _) -> stamp > best) newest -> Some (stamp, text)
           | Typed _ | Read _ | Let_go _ | Reviewed _ -> newest)
         None arrivals)
  in
  let printed arrivals =
    String.concat ", "
      (List.map
         (function
           | Typed (stamp, text) -> Printf.sprintf "%d %S" stamp text
           | Read text -> Printf.sprintf "disk %S" text
           | Let_go stamp -> Printf.sprintf "let go at %d" stamp
           | Reviewed text -> Printf.sprintf "review %S" text)
         arrivals)
  in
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
      Test.make ~name:"the changes sent while undoing and redoing an edit history bring the server to each text" ~count
        ~print:(fun (base, edits, moves) -> Printf.sprintf "%S, %d edits, %d moves" base (List.length edits) (List.length moves))
        Gen.(triple Pbt.utf8 (list_size (int_range 1 8) (triple nat nat_small Pbt.utf8)) (list_size (int_range 1 20) (oneof_list [ `Undo; `Redo ])))
        (fun (base, edits, moves) ->
          let edited text (at, removed, inserted) =
            let starts = Array.of_list (characters text @ [ String.length text ]) in
            let first = at mod Array.length starts in
            let last = min (Array.length starts - 1) (first + removed) in
            String.sub text 0 starts.(first) ^ inserted ^ String.sub text starts.(last) (String.length text - starts.(last))
          in
          let history = Array.of_list (List.rev (List.fold_left (fun texts edit -> edited (List.hd texts) edit :: texts) [ base ] edits)) in
          let _, walked =
            List.fold_left
              (fun (at, texts) move ->
                let at = match move with `Undo -> max 0 (at - 1) | `Redo -> min (Array.length history - 1) (at + 1) in
                (at, history.(at) :: texts))
              (Array.length history - 1, [])
              moves
          in
          let texts = Array.to_list history @ List.rev walked in
          List.for_all2 (fun held text -> applied held text = text) (List.filteri (fun index _ -> index < List.length texts - 1) texts) (List.tl texts));
      Test.make ~name:"whatever order an editor's texts and disk reads arrive in, the server keeps the newest stamp's text" ~count ~print:printed
        Gen.(
          list_size (int_range 1 10) (pair bool Pbt.utf8) >>= fun made ->
          shuffle_list (List.mapi (fun index (typed, text) -> if typed then Typed (index + 1, text) else Read text) made))
        (fun arrivals ->
          let held, ok = arrived arrivals in
          ok && Option.fold ~none:true ~some:(fun text -> Option.map (fun (held : Lsp_document.t) -> held.text.text) held = Some text) (newest arrivals));
      Test.make ~name:"an editor that let go and opened the file again keeps its newest text, whenever the letting go arrives" ~count ~print:printed
        Gen.(
          pair (list_size (int_range 0 5) Pbt.utf8) (list_size (int_range 0 5) Pbt.utf8) >>= fun (before, after) ->
          let gone = List.length before in
          pair (shuffle_list (List.mapi (fun index text -> Typed (index + 1, text)) before))
            (shuffle_list (Let_go gone :: List.mapi (fun index text -> Typed (gone + index + 1, text)) after))
          |> map (fun (earlier, later) -> earlier @ later))
        (fun arrivals ->
          let held, ok = arrived arrivals in
          let reopened =
            List.filter
              (function
                | Typed (stamp, _) -> List.exists (function Let_go gone -> stamp > gone | Typed _ | Read _ | Reviewed _ -> false) arrivals
                | Read _ | Let_go _ | Reviewed _ -> false)
              arrivals
          in
          ok && Option.map (fun (held : Lsp_document.t) -> held.text.text) held = newest reopened);
      Test.make ~name:"a change under review answers its own call and leaves the document to its editor, whose next text at its stamp brings the server back"
        ~count ~print:printed
        Gen.(
          pair (list_size (int_range 1 6) Pbt.utf8) (list_size (int_range 1 3) Pbt.utf8)
          |> map (fun (typed, reviewed) -> List.mapi (fun index text -> Typed (index + 1, text)) typed @ List.map (fun text -> Reviewed text) reviewed))
        (fun arrivals ->
          let typed = List.filter_map (function Typed (stamp, text) -> Some (stamp, text) | Read _ | Let_go _ | Reviewed _ -> None) arrivals in
          let stamp, text = List.nth typed (List.length typed - 1) in
          let answered, ok =
            List.fold_left
              (fun (held, ok) arrival ->
                match arrival with
                | Reviewed reviewed ->
                    let after = Lsp_document.held (Lsp_document.step held Reviewing reviewed) in
                    (Some after, ok && after.text.text = reviewed && after.holder = Lsp_document.Editor stamp)
                | Typed (stamp, text) -> (Some (Lsp_document.held (Lsp_document.step held (Stamped stamp) text)), ok)
                | Read _ | Let_go _ -> (held, ok))
              (None, true) arrivals
          in
          let back = Lsp_document.held (Lsp_document.step answered (Stamped stamp) text) in
          (ok && back.text.text = text) || Test.fail_reportf "after the review the server holds %S" back.text.text);
      Test.make ~name:"a change under review answers its own call and leaves the document to its editor, whose next text at its stamp brings the server back"
        ~count ~print:printed
        Gen.(
          pair (list_size (int_range 1 6) Pbt.utf8) (list_size (int_range 1 3) Pbt.utf8)
          |> map (fun (typed, reviewed) -> List.mapi (fun index text -> Typed (index + 1, text)) typed @ List.map (fun text -> Reviewed text) reviewed))
        (fun arrivals ->
          let typed = List.filter_map (function Typed (stamp, text) -> Some (stamp, text) | Read _ | Let_go _ | Reviewed _ -> None) arrivals in
          let stamp, text = List.nth typed (List.length typed - 1) in
          let answered, ok =
            List.fold_left
              (fun (held, ok) arrival ->
                match arrival with
                | Reviewed reviewed ->
                    let after = Lsp_document.held (Lsp_document.step held Reviewing reviewed) in
                    (Some after, ok && after.text.text = reviewed && after.holder = Lsp_document.Editor stamp)
                | Typed (stamp, text) -> (Some (Lsp_document.held (Lsp_document.step held (Stamped stamp) text)), ok)
                | Read _ | Let_go _ -> (held, ok))
              (None, true) arrivals
          in
          let back = Lsp_document.held (Lsp_document.step answered (Stamped stamp) text) in
          (ok && back.text.text = text) || Test.fail_reportf "after the review the server holds %S" back.text.text);
    ]
