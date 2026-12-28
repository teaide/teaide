(* Find and replace over a file's text: what a search shows is what a replacement changes, match by match, and nothing
   else in the file moves. *)
open QCheck2

let asked ?(regex = false) ?(whole = false) ?(caseless = false) pattern replacement : Files_search.asked =
  let flag on = Some (match on with true -> Derived.Flag.On | false -> Off) in
  { pattern; replacement; regex = flag regex; ignore_case = flag caseless; whole_word = flag whole; include_ = None; exclude = None }

let text =
  Gen.(
    map (String.concat "")
      (list_size (int_range 0 24)
         (oneof_weighted [ (6, oneof_list [ "a"; "b"; "ab"; "A"; "_"; "."; " "; "é"; "\\" ]); (2, pure "\n"); (1, pure "\r\n"); (1, pure "\r") ])))

let regex =
  let atom = Gen.oneof_list [ "a"; "b"; "."; "[ab]"; "[^a]"; "\\w"; "\\s"; "(a|ab)"; "\\."; "\\\\" ] in
  Gen.(
    map3 (fun opens atoms closes -> opens ^ String.concat "" atoms ^ closes)
      (oneof_weighted [ (4, pure ""); (2, oneof_list [ "^"; "\\A"; "\\b" ]) ])
      (list_size (int_range 1 3) (map2 ( ^ ) atom (oneof_weighted [ (4, pure ""); (1, oneof_list [ "+"; "?"; "*" ]) ])))
      (oneof_weighted [ (4, pure ""); (2, oneof_list [ "$"; "\\z"; "\\Z"; "\\b" ]) ]))

let query = Gen.(oneof [ map (fun word -> (word, false)) (oneof_list [ "a"; "ab"; "."; "\\"; "é"; " " ]); map (fun regex -> (regex, true)) regex ])

let read asked = match Files_search.parse asked with Ok search -> search | Error _ -> assume_fail ()

let () =
  Pbt.run
    [
      Test.make ~name:"a replacement changes exactly the matches a search shows, and the chosen and the skipped ones make up all" ~count:(Pbt.count 3000)
        ~print:Print.(triple (pair string bool) (triple bool bool string) (list int))
        Gen.(triple query (triple bool bool text) (list_size (int_range 0 4) (int_range 0 6)))
        (fun ((pattern, regex), (whole, caseless, text), chosen) ->
          let search = read (asked ~regex ~whole ~caseless pattern "<>") in
          let shown = List.length (Files_search.hits search text) in
          let every, changed = Files_search.rewritten search Every text in
          let _, kept = Files_search.rewritten search (Only chosen) text and _, others = Files_search.rewritten search (Except chosen) text in
          (changed = shown || Test.fail_reportf "a search shows %d, a replacement changes %d" shown changed)
          && (kept + others = shown || Test.fail_reportf "%d chosen and %d others of %d" kept others shown)
          && (shown > 0 || String.equal every text || Test.fail_report "the text changed with no match")
          && String.equal (fst (Files_search.rewritten search (Only []) text)) text);
      Test.make ~name:"plain text is replaced as text, wherever it stands in a line" ~count:(Pbt.count 2000)
        ~print:Print.(triple string string string)
        Gen.(triple (oneof_list [ "a"; "ab"; "."; "\\"; "é"; "$&" ]) (oneof_list [ ""; "$1"; "\\n"; "x"; "aa" ]) text)
        (fun (pattern, replacement, text) ->
          let rec swapped at =
            if at >= String.length text then ""
            else if at + String.length pattern <= String.length text && String.equal (String.sub text at (String.length pattern)) pattern then replacement ^ swapped (at + String.length pattern)
            else String.make 1 text.[at] ^ swapped (at + 1)
          in
          let given, _ = Files_search.rewritten (read (asked pattern replacement)) Every text in
          String.equal given (swapped 0) || Test.fail_reportf "got %S, not %S" given (swapped 0));
    ]
