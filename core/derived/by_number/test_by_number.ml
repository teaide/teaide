open QCheck2

type piece = { line : string; count : By_number.count }

let pieces =
  [
    { line = {|let _ = fun now -> now *. 1000.|}; count = { scaled = 1; statuses = 0; labelled = 0 } };
    { line = {|let _ = fun ms -> ms / 1000|}; count = { scaled = 1; statuses = 0; labelled = 0 } };
    { line = {|let _ = fun n -> n * 1024|}; count = { scaled = 0; statuses = 0; labelled = 0 } };
    { line = {|let _ = fun status -> status = 404|}; count = { scaled = 0; statuses = 1; labelled = 0 } };
    { line = {|let _ = fun status -> status >= 200 && status < 300|}; count = { scaled = 0; statuses = 2; labelled = 0 } };
    { line = {|let _ = fun response -> match response.status with 401 | 403 -> 1 | _ -> 0|}; count = { scaled = 0; statuses = 2; labelled = 0 } };
    { line = {|let _ = function Ok { status = 200; _ } -> 1 | _ -> 0|}; count = { scaled = 0; statuses = 1; labelled = 0 } };
    { line = {|let _ = function 0 | 1 | 255 -> 1 | _ -> 0|}; count = { scaled = 0; statuses = 0; labelled = 0 } };
    { line = {|let _ = fun octet -> octet = 192|}; count = { scaled = 0; statuses = 0; labelled = 0 } };
    { line = {|let _ = fun f -> f ~timeout:20. ~seconds:5 ()|}; count = { scaled = 0; statuses = 0; labelled = 2 } };
    { line = {|let _ = fun f timeout -> f ~timeout ~port:(int_of_string "1") ()|}; count = { scaled = 0; statuses = 0; labelled = 0 } };
    { line = {|let _ = fun f -> f ~count:3 ()|}; count = { scaled = 0; statuses = 0; labelled = 0 } };
    { line = {|let _ = "status = 404 and x *. 1000."|}; count = { scaled = 0; statuses = 0; labelled = 0 } };
    { line = {|(* status = 404 *)|}; count = { scaled = 0; statuses = 0; labelled = 0 } };
  ]

let source chosen = String.concat "\n" (List.map (fun piece -> piece.line) chosen)

let sum chosen =
  List.fold_left
    (fun (sum : By_number.count) piece ->
      { By_number.scaled = sum.scaled + piece.count.scaled; statuses = sum.statuses + piece.count.statuses; labelled = sum.labelled + piece.count.labelled })
    { scaled = 0; statuses = 0; labelled = 0 } chosen

let read = function Ok value -> value | Error (`By_number why) -> Test.fail_report why

let () =
  let files = Gen.(list_size (int_range 0 20) (oneof_list pieces)) in
  let counted chosen = read (By_number.counted [ ("core/a.ml", source chosen) ]) in
  Pbt.run
    [
      Test.make ~name:"seconds scaled by hand, statuses and numbers given to unit-named arguments are counted, never in a comment or a string"
        ~count:(Pbt.count 300) ~print:source files (fun chosen -> By_number.total (counted chosen) = sum chosen);
      Test.make ~name:"a baseline reads back as it was written, and a change from it says which way it went" ~count:(Pbt.count 300)
        ~print:(fun (was, now) -> source was ^ "\n\n" ^ source now)
        (Gen.pair files files)
        (fun (was, now) ->
          let was = counted was and now = counted now in
          let back = read (By_number.baseline (By_number.to_baseline was)) in
          let w = By_number.total was and n = By_number.total now in
          By_number.changes ~baseline:back was = []
          && (n.scaled > w.scaled || n.statuses > w.statuses || n.labelled > w.labelled)
             = List.exists (function By_number.Rose _ -> true | Fell _ -> false) (By_number.changes ~baseline:was now));
    ]
