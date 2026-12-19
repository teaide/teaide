open QCheck2

type piece = { line : string; count : By_string.count }

let pieces =
  [
    { line = {|let _ = function "open" -> 1 | "closed" -> 2 | _ -> 3|}; count = { matched = 2; compared = 0; printed = 0 } };
    { line = {|let _ = function "a" | "b" -> 1 | _ -> 0|}; count = { matched = 2; compared = 0; printed = 0 } };
    { line = {|let _ = fun kind -> kind = "file"|}; count = { matched = 0; compared = 1; printed = 0 } };
    { line = {|let _ = fun kind -> "dir" <> kind|}; count = { matched = 0; compared = 1; printed = 0 } };
    { line = {|let _ = fun kind -> String.equal kind "x"|}; count = { matched = 0; compared = 1; printed = 0 } };
    { line = {|let _ = fun line -> String.starts_with ~prefix:"Needs:" line|}; count = { matched = 0; compared = 1; printed = 0 } };
    { line = {|let _ = fun name -> String.ends_with ~suffix:".ml" name|}; count = { matched = 0; compared = 1; printed = 0 } };
    { line = {|let _ = fun prefix line -> String.starts_with ~prefix line|}; count = { matched = 0; compared = 0; printed = 0 } };
    { line = {|let _ = fun a b -> a = b|}; count = { matched = 0; compared = 0; printed = 0 } };
    { line = {|type kind = File [@name "file"] | Dir [@name "dir"] [@@deriving json]|}; count = { matched = 0; compared = 0; printed = 0 } };
    { line = {|let _ = "function \"a\" -> kind = \"b\""|}; count = { matched = 0; compared = 0; printed = 0 } };
    { line = {|(* match kind with "a" -> kind = "b" *)|}; count = { matched = 0; compared = 0; printed = 0 } };
    { line = {|let _ = function Reads -> "reads" | Acts -> "acts"|}; count = { matched = 0; compared = 0; printed = 2 } };
    { line = {|let _ = fun way -> match way with `Demo | `Live -> "on" | `Off -> "off"|}; count = { matched = 0; compared = 0; printed = 2 } };
    { line = {|let _ = function Some _ -> "some" | None -> "" | [] -> "empty"|}; count = { matched = 0; compared = 0; printed = 0 } };
    { line = {|let _ = function Named name -> name | Unnamed -> "nobody"|}; count = { matched = 0; compared = 0; printed = 1 } };
    { line = {|let _ = function Ready -> "Ready to record" | Busy -> "busy"|}; count = { matched = 0; compared = 0; printed = 1 } };
  ]

let source chosen = String.concat "\n" (List.map (fun piece -> piece.line) chosen)

let sum chosen =
  List.fold_left
    (fun (sum : By_string.count) piece ->
      { By_string.matched = sum.matched + piece.count.matched; compared = sum.compared + piece.count.compared; printed = sum.printed + piece.count.printed })
    { matched = 0; compared = 0; printed = 0 } chosen

let read = function Ok value -> value | Error (`By_string why) -> Test.fail_report why

let () =
  let files = Gen.(list_size (int_range 0 20) (oneof_list pieces)) in
  let counted allowed chosen = read (By_string.counted (read (By_string.allowances allowed)) [ ("core/a.ml", source chosen) ]) in
  Pbt.run
    [
      Test.make ~name:"string literals matched on, compared against and printed for a constructor are counted, never in a comment, a string or an attribute; an allowed file has none"
        ~count:(Pbt.count 300) ~print:source files (fun chosen ->
          By_string.total (counted "" chosen) = sum chosen && By_string.total (counted "core/a.ml other people's words\n" chosen) = { matched = 0; compared = 0; printed = 0 });
      Test.make ~name:"a baseline reads back as it was written, and a change from it says which way it went" ~count:(Pbt.count 300)
        ~print:(fun (was, now) -> source was ^ "\n\n" ^ source now)
        (Gen.pair files files)
        (fun (was, now) ->
          let was = counted "" was and now = counted "" now in
          let back = read (By_string.baseline (By_string.to_baseline was)) in
          let w = By_string.total was and n = By_string.total now in
          By_string.changes ~baseline:back was = []
          && List.for_all
               (fun (change : By_string.change) ->
                 match change with
                 | Rose { was; now; _ } -> now.matched > was.matched || now.compared > was.compared || now.printed > was.printed
                 | Fell { was; now; _ } -> now.matched <= was.matched && now.compared <= was.compared && now.printed <= was.printed && was <> now)
               (By_string.changes ~baseline:was now)
          && (n.matched > w.matched || n.compared > w.compared || n.printed > w.printed) = List.exists (function By_string.Rose _ -> true | Fell _ -> false) (By_string.changes ~baseline:was now));
    ]
