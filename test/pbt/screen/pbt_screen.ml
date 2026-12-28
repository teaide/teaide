(* What a program's output leaves on a terminal's screen: the same however the output is cut into pieces, always inside
   the screen, and plain lines are there word for word, on the screen or in the history. *)
open QCheck2

let pieces =
  Gen.(
    let number = oneof_weighted [ (6, map string_of_int (int_range 0 30)); (1, pure ""); (1, pure (string_of_int max_int)); (1, pure "99999999999999999999") ] in
    let final = oneof_list (List.of_seq (String.to_seq "@ABCDEFGHJKLMPSTXrsudf`aeqhl")) in
    oneof_weighted
      [
        (6, string_size ~gen:(oneof [ char_range 'a' 'z'; pure ' ' ]) (int_range 0 14));
        (3, oneof_list [ "\n"; "\r\n"; "\r"; "\t"; "\b"; "\x0b" ]);
        (2, oneof_list [ "é"; "ж"; "—"; "漢"; "🙂"; "\xe2"; "\xf0\x9f"; "\xff"; "\x80" ]);
        (5, map3 (fun mark numbers final -> Printf.sprintf "\x1b[%s%s%c" mark (String.concat ";" numbers) final) (oneof_weighted [ (5, pure ""); (1, pure "?") ]) (list_size (int_range 0 3) number) final);
        (2, oneof_list [ "\x1b7"; "\x1b8"; "\x1bD"; "\x1bE"; "\x1bM"; "\x1bc"; "\x1b(B"; "\x1b[?1049h"; "\x1b[?1049l"; "\x1b]0;title\x07"; "\x1b]8;;x\x1b\\"; "\x1b[31;1m" ]);
      ])

let sized cols rows = Option.get (Size.make ~cols ~rows)
let size = Gen.map2 sized (Gen.int_range 2 24) (Gen.int_range 1 9)
let print_size (size : Size.t) = Printf.sprintf "%dx%d" size.rows size.cols

let length text =
  let rec from at count = if at >= String.length text then count else from (at + Uchar.utf_decode_length (String.get_utf_8_uchar text at)) (count + 1) in
  from 0 0

let inside (view : Screen.view) (size : Size.t) =
  (List.length view.lines = size.rows || Test.fail_reportf "%d rows" (List.length view.lines))
  && (List.for_all (fun line -> length line <= size.cols) view.lines || Test.fail_report "a line is wider than the screen")
  && ((view.cursor.row >= 1 && view.cursor.row <= size.rows && view.cursor.column >= 1 && view.cursor.column <= size.cols) || Test.fail_report "the cursor is off the screen")

let () =
  Pbt.run
    [
      Test.make ~name:"output cut anywhere leaves the same screen, and every screen is whole, through any change of size" ~count:(Pbt.count 600)
        ~print:Print.(triple print_size (list string) (pair (list int) print_size))
        Gen.(triple size (list_size (int_range 0 25) pieces) (pair (list_size (int_range 0 8) (int_range 0 400)) size))
        (fun (size, pieces, (cuts, next)) ->
          let output = String.concat "" pieces in
          let shown feeds =
            let screen = Screen.create size in
            List.iter (Screen.feed screen) feeds;
            screen
          in
          let cuts = List.sort_uniq Int.compare (0 :: String.length output :: List.filter (fun at -> at < String.length output) cuts) in
          let rec parts = function from :: (till :: _ as rest) -> String.sub output from (till - from) :: parts rest | [ _ ] | [] -> [] in
          let whole = shown [ output ] and cut = shown (parts cuts) in
          let view = Screen.view whole ~scrollback:10_000 in
          (view = Screen.view cut ~scrollback:10_000 || Test.fail_report "the cuts changed the screen")
          && inside view size
          &&
          (Screen.resize whole next;
           inside (Screen.view whole ~scrollback:0) next && (Screen.feed whole output; inside (Screen.view whole ~scrollback:0) next)));
      Test.make ~name:"plain lines are in the screen and its history word for word, the last ones on the screen" ~count:(Pbt.count 400)
        ~print:Print.(pair print_size (list string))
        Gen.(pair size (list_size (int_range 1 30) (string_size ~gen:(char_range 'a' 'z') (int_range 1 60))))
        (fun (size, lines) ->
          let screen = Screen.create size in
          Screen.feed screen (String.concat "\r\n" lines);
          let rec wrapped line = if String.length line <= size.cols then [ line ] else String.sub line 0 size.cols :: wrapped (String.sub line size.cols (String.length line - size.cols)) in
          let expected = List.concat_map wrapped lines in
          Screen.transcript screen = expected || Test.fail_reportf "got %s" (String.concat "|" (Screen.transcript screen)));
      Test.make ~name:"a broken character hides nothing written after it" ~count:(Pbt.count 200) ~print:Print.(pair string string)
        Gen.(pair (oneof_list [ "\xe2"; "\xf0\x9f"; "\xc3"; "\xff"; "\x80" ]) (string_size ~gen:(char_range 'a' 'z') (int_range 1 4)))
        (fun (broken, word) ->
          let screen = Screen.create (sized 40 2) in
          Screen.feed screen (broken ^ word);
          let shown = List.hd (Screen.view screen ~scrollback:0).lines in
          String.ends_with ~suffix:word shown || Test.fail_reportf "shows %S" shown);
      Test.make ~name:"a window made lower loses no line, whichever screen is shown meanwhile" ~count:(Pbt.count 400)
        ~print:Print.(triple (list string) (list int) string)
        Gen.(triple (list_size (int_range 1 20) (string_size ~gen:(char_range 'a' 'z') (int_range 1 8))) (list_size (int_range 1 4) (int_range 1 12)) (oneof_list [ ""; "\x1b[?1049h"; "\x1b[?1049hother\r\nscreen" ]))
        (fun (lines, heights, meanwhile) ->
          let screen = Screen.create (sized 8 12) in
          Screen.feed screen (String.concat "\r\n" lines);
          Screen.feed screen meanwhile;
          List.iter (fun rows -> Screen.resize screen (sized 8 rows)) heights;
          Screen.feed screen (match meanwhile with "" -> "" | _ -> "\x1b[?1049l");
          Screen.transcript screen = lines || Test.fail_reportf "got %s" (String.concat "|" (Screen.transcript screen)));
      Test.make ~name:"a sequence the next one cuts short shows none of either" ~count:(Pbt.count 200) ~print:Print.(triple string string string)
        Gen.(
          triple
            (oneof_list [ "\x1b"; "\x1b["; "\x1b[3"; "\x1b]0;title"; "\x1bPq"; "\x1b]0;title\x1b" ])
            (oneof_list [ "\x1b[1m"; "\x1b]2;name\x07"; "\x1b(B"; "\x1b]2;name\x1b\\" ])
            (string_size ~gen:(char_range 'a' 'z') (int_range 1 4)))
        (fun (unfinished, next, word) ->
          let screen = Screen.create (sized 40 2) in
          Screen.feed screen (unfinished ^ next ^ word);
          let shown = List.hd (Screen.view screen ~scrollback:0).lines in
          String.equal shown word || Test.fail_reportf "shows %S" shown);
      Test.make ~name:"a move of any length stops at the screen's edge" ~count:(Pbt.count 200) ~print:Print.(triple print_size int string)
        Gen.(triple size (int_range 0 30) (oneof_list [ "25"; "1000"; string_of_int max_int; "99999999999999999999" ]))
        (fun (size, start, far) ->
          let at moves =
            let screen = Screen.create size in
            Screen.feed screen (Printf.sprintf "\x1b[%d;%dH%s" (start + 1) (start + 1) moves);
            (Screen.view screen ~scrollback:0).cursor
          in
          at (Printf.sprintf "\x1b[%sB\x1b[%sC" far far) = { row = size.rows; column = size.cols }
          && at (Printf.sprintf "\x1b[%sA\x1b[%sD" far far) = { row = 1; column = 1 });
    ]
