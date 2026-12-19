open QCheck2

let line = Gen.(map (String.concat "") (list_size (int_range 0 12) (oneof_list [ "a"; "b"; "x"; " "; "=="; "<"; ">"; "("; "Widget.text"; "\t"; "é" ])))

let lines = Gen.(list_size (int_range 1 12) line)

let contains piece whole =
  let n = String.length piece in
  let rec at i = i + n <= String.length whole && (String.sub whole i n = piece || at (i + 1)) in
  at 0

let times piece whole =
  let n = String.length piece in
  let rec at i count = if i + n > String.length whole then count else at (i + 1) (if String.sub whole i n = piece then count + 1 else count) in
  at 0 0

let marked text = List.exists (fun line -> List.mem (String.trim line) [ "<<<<<<< SEARCH"; "======="; ">>>>>>> REPLACE" ]) (String.split_on_char '\n' text)

let () =
  Pbt.run
    [
      Test.make ~name:"edits: a block whose search is found once replaces exactly that piece" ~count:(Pbt.count 500)
        Gen.(quad lines (int_range 0 11) (int_range 1 4) lines)
        (fun (text, from, size, replacement) ->
          let from = min from (List.length text - 1) in
          let piece = List.filteri (fun at _ -> at >= from && at < from + size) text in
          let search = String.concat "\n" piece and replace = String.concat "\n" replacement and whole = String.concat "\n" text in
          assume (search <> "" && times search whole = 1 && (not (marked whole)) && not (marked replace));
          let at = match from with 0 -> 0 | _ -> String.length (String.concat "\n" (List.filteri (fun at _ -> at < from) text)) + 1 in
          match Option.map (fun edits -> Edits.apply edits whole) (Edits.parse ("Here is the fix.\n\n" ^ Edits.render ~search ~replace ^ "\n")) with
          | Some (Ok changed) -> changed = String.sub whole 0 at ^ replace ^ String.sub whole (at + String.length search) (String.length whole - at - String.length search)
          | Some (Error _) | None -> false);
      Test.make ~name:"edits: a search found nowhere is missing, found twice repeated, and nothing changes" ~count:(Pbt.count 300) Gen.(pair lines line)
        (fun (text, piece) ->
          let whole = String.concat "\n" text in
          assume (piece <> "" && String.trim piece <> "" && not (marked piece));
          let applied text = Option.map (fun edits -> Edits.apply edits text) (Edits.parse (Edits.render ~search:piece ~replace:"zz")) in
          match (times piece whole, applied whole, applied (whole ^ "\n" ^ piece ^ "\n" ^ piece)) with
          | 0, Some (Error (`Edits (Edits.Missing missing))), Some (Error (`Edits (Edits.Repeated repeated))) -> missing = piece && repeated = piece
          | n, _, Some (Error (`Edits (Edits.Repeated _))) when n > 0 -> true
          | _ -> false);
      Test.make ~name:"edits: what render writes, parse reads back, in order" ~count:(Pbt.count 300)
        Gen.(list_size (int_range 1 4) (pair lines lines))
        (fun blocks ->
          let blocks = List.map (fun (search, replace) -> (String.concat "\n" search, String.concat "\n" replace)) blocks in
          assume (List.for_all (fun (search, replace) -> search <> "" && (not (marked search)) && not (marked replace)) blocks);
          match Edits.parse (String.concat "\nand then\n" (List.map (fun (search, replace) -> Edits.render ~search ~replace) blocks)) with
          | Some edits ->
              let first, rest = (edits :> Edits.block * Edits.block list) in
              List.map (fun (block : Edits.block) -> (block.search, block.replace)) (first :: rest) = blocks
          | None -> false);
      Test.make ~name:"edits: what the chat shows of an answer with blocks, at any point of its stream, is only the words before them"
        ~count:(Pbt.count 500)
        Gen.(quad lines (list_size (int_range 1 3) (pair lines lines)) (int_range 0 400) (oneof_list [ "\n"; "\n\n"; "\n  " ]))
        (fun (words, blocks, cut, between) ->
          let said = String.concat "\n" words in
          assume ((not (marked said)) && not (contains "<<<<<<<" said));
          let answer = said ^ between ^ String.concat "\n" (List.map (fun (search, replace) -> Edits.render ~search:(String.concat "\n" search) ~replace:(String.concat "\n" replace)) blocks) in
          let streamed = String.sub answer 0 (min cut (String.length answer)) in
          Option.fold ~none:true
            ~some:(fun shown ->
              (not (contains "<<<<<<<" shown)) && (not (marked shown))
              && List.exists (fun upto -> String.trim (String.sub said 0 upto) = shown) (List.init (String.length said + 1) Fun.id))
            (Plan.public_message streamed));
      Test.make ~name:"edits: an answer without the opening of a block keeps all its words" ~count:(Pbt.count 300) lines (fun text ->
          assume (List.for_all (fun line -> not (String.starts_with ~prefix:(String.trim line) "<<<<<<< SEARCH")) text);
          Edits.prose (String.concat "\n" text) = String.concat "\n" text);
      Test.make ~name:"edits: an answer without a block has none" ~count:(Pbt.count 300) Pbt.utf8 (fun text ->
          assume (not (contains "<<<<<<< SEARCH" text));
          Edits.parse text = None);
    ]
