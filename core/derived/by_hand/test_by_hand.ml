open QCheck2

type piece = { line : string; count : By_hand.count }

let pieces =
  [
    { line = {|let _ = `Assoc [ ("a", `Int 1) ]|}; count = { built = 2; taken = 0 } };
    { line = {|let _ = `Assoc [ ("a", `Assoc []) ]|}; count = { built = 2; taken = 0 } };
    { line = {|let _ = fun s -> [ ("summary", `String s); ("labels", `List []); ("assignee", `Null) ]|}; count = { built = 3; taken = 0 } };
    { line = {|let _ = fun f -> (f { name = "a" } :> Yojson.Safe.t)|}; count = { built = 0; taken = 0 } };
    { line = {|let _ = function `String s -> Some s | `Null -> None | _ -> None|}; count = { built = 0; taken = 2 } };
    { line = {|let _ = function `Assoc fields -> List.assoc_opt "a" fields | _ -> None|}; count = { built = 0; taken = 2 } };
    { line = {|let _ = fun json -> Yojson.Safe.Util.(to_string (member "a" json))|}; count = { built = 0; taken = 1 } };
    { line = {|let _ = fun json -> Yojson.Safe.Util.member "a" json|}; count = { built = 0; taken = 1 } };
    { line = {|let _ = fun name fields -> List.assoc_opt name fields|}; count = { built = 0; taken = 0 } };
    { line = {|type t = { a : int } [@@deriving json]|}; count = { built = 0; taken = 0 } };
    { line = {|let _ = "`Assoc [] member \"a\""|}; count = { built = 0; taken = 0 } };
    { line = {|(* `Assoc [ ("a", member "b" json) ] *)|}; count = { built = 0; taken = 0 } };
  ]

let source chosen = String.concat "\n" (List.map (fun piece -> piece.line) chosen)

let sum chosen =
  List.fold_left
    (fun (sum : By_hand.count) piece -> { By_hand.built = sum.built + piece.count.built; taken = sum.taken + piece.count.taken })
    { built = 0; taken = 0 } chosen

let read = function Ok value -> value | Error (`By_hand why) -> Test.fail_report why

let () =
  let files = Gen.(list_size (int_range 0 20) (oneof_list pieces)) in
  let counted allowed chosen = read (By_hand.counted (read (By_hand.allowances allowed)) [ ("core/a.ml", source chosen) ]) in
  Pbt.run
    [
      Test.make ~name:"JSON built and taken by hand is counted, never in a comment, a string or a derived type; an allowed file has none" ~count:(Pbt.count 300)
        ~print:source files (fun chosen -> By_hand.total (counted "" chosen) = sum chosen && By_hand.total (counted "core/a.ml not ours\n" chosen) = { built = 0; taken = 0 });
      Test.make ~name:"a baseline reads back as it was written, and a change from it says which way it went" ~count:(Pbt.count 300)
        ~print:(fun (was, now) -> source was ^ "\n\n" ^ source now)
        (Gen.pair files files)
        (fun (was, now) ->
          let before = sum was and after = sum now in
          match By_hand.changes ~baseline:(read (By_hand.baseline (By_hand.to_baseline (counted "" was)))) (counted "" now) with
          | [] -> before = after
          | [ Rose _ ] -> after.built > before.built || after.taken > before.taken
          | [ Fell _ ] -> before <> after && after.built <= before.built && after.taken <= before.taken
          | _ :: _ :: _ -> false);
    ]
