open QCheck2

type piece = { line : string; count : By_value.count }

let only ?(strings = 0) ?(chars = 0) ?(units = 0) ?(bools = 0) ?(derivable = 0) line = { line; count = { By_value.strings; chars; units; bools; derivable } }

let pieces =
  [
    only ~strings:1 {|let _ = fun flag flags -> List.mem flag [ "--json"; "--quiet" ]|};
    only ~strings:1 {|let _ = fun flags -> List.mem "--json" flags|};
    only {|let _ = fun flag flags -> List.mem flag flags|};
    only ~strings:1 {|let _ = fun pairs -> List.assoc_opt "name" pairs|};
    only ~strings:1 {|let _ = fun kind -> kind = Some "file"|};
    only ~strings:1 {|let _ = fun pair -> pair = ("a", 1)|};
    only {|let _ = fun kind -> kind = "file"|};
    only ~strings:1 {|let _ = List.filter (( <> ) "")|};
    only ~strings:1 {|let _ = fun name line -> String.starts_with ~prefix:(name ^ ":") line|};
    only {|let _ = fun prefix line -> String.starts_with ~prefix line|};
    only ~strings:1 {|let _ = fun id -> "goal:" ^ id|};
    only {|let _ = fun id -> "teaide: " ^ id|};
    only ~strings:1 {|let _ = fun line -> match String.split_on_char ' ' line with [ a; b ] -> a ^ b | _ -> ""|};
    only {|let _ = fun line -> String.concat "," (String.split_on_char ' ' line)|};
    only ~chars:2 {|let _ = function 'a' -> 1 | '0' .. '9' -> 2 | _ -> 3|};
    only ~chars:1 {|let _ = fun c -> c = '-'|};
    only ~chars:1 {|let _ = fun c -> c >= 'a'|};
    only ~units:1 {|let _ = Lwt_unix.sleep 2.|};
    only {|let _ = fun span -> Lwt_unix.sleep span|};
    only ~units:1 {|let _ = Unix.sleepf 0.5|};
    only ~bools:1 {|let _ = fun f -> f ~recursive:true|};
    only ~bools:2 {|let _ = fun f -> f true false|};
    only {|let _ = fun a b -> a && b|};
    only ~derivable:1 {|let equal a b = a = b|};
    only ~derivable:1 {|let compare_kind a b = compare a b|};
    only ~derivable:1 {|let all = [ Reads; Writes; Runs ]|};
    only ~derivable:1 {|let calls = [ ("bash", Bash); ("read", Read) ]|};
    only {|let one = [ Reads ]|};
    only {|let words = [ "a"; "b" ]|};
    only {|type kind = File [@name "file"] | Dir [@name "dir"] [@@deriving json, enumerate]|};
    only {|let _ = "List.mem x [ \"a\" ]; c = 'x'; Lwt_unix.sleep 2."|};
    only {|(* List.mem x [ "a" ]; c = 'x'; f true *)|};
  ]

let source chosen = String.concat "\n" (List.map (fun piece -> piece.line) chosen)

let sum chosen =
  List.fold_left
    (fun (sum : By_value.count) piece ->
      {
        By_value.strings = sum.strings + piece.count.strings;
        chars = sum.chars + piece.count.chars;
        units = sum.units + piece.count.units;
        bools = sum.bools + piece.count.bools;
        derivable = sum.derivable + piece.count.derivable;
      })
    { strings = 0; chars = 0; units = 0; bools = 0; derivable = 0 }
    chosen

let read = function Ok value -> value | Error (`By_value why) -> Test.fail_report why

let () =
  let files = Gen.(list_size (int_range 0 20) (oneof_list pieces)) in
  let counted allowed chosen = read (By_value.counted (read (By_value.allowances allowed)) [ ("core/lexer/a.ml", source chosen) ]) in
  Pbt.run
    [
      Test.make ~name:"bare values a type should hold are counted per column, never in a comment, a string or an attribute" ~count:(Pbt.count 300) ~print:source
        files (fun chosen -> By_value.total (counted "" chosen) = sum chosen);
      Test.make ~name:"an allowed file or folder has none in its column and keeps the others" ~count:(Pbt.count 300)
        ~print:(fun (column, chosen) -> By_value.string_of_column column ^ "\n" ^ source chosen)
        Gen.(pair (oneof_list By_value.all_of_column) files)
        (fun (column, chosen) ->
          let whole = sum chosen in
          let kept = By_value.total (counted ("core/lexer " ^ By_value.string_of_column column ^ " a lexer of someone's syntax\n") chosen) in
          kept
          = (match column with
            | Strings -> { whole with strings = 0 }
            | Chars -> { whole with chars = 0 }
            | Units -> { whole with units = 0 }
            | Bools -> { whole with bools = 0 }
            | Derivable -> { whole with derivable = 0 }));
      Test.make ~name:"a baseline reads back as it was written, and a change from it says which way it went" ~count:(Pbt.count 300)
        ~print:(fun (was, now) -> source was ^ "\n\n" ^ source now)
        (Gen.pair files files)
        (fun (was, now) ->
          let was = counted "" was and now = counted "" now in
          let back = read (By_value.baseline (By_value.to_baseline was)) in
          By_value.changes ~baseline:back was = []
          && List.for_all
               (fun (change : By_value.change) ->
                 match change with
                 | Rose { was; now; _ } -> now.strings > was.strings || now.chars > was.chars || now.units > was.units || now.bools > was.bools || now.derivable > was.derivable
                 | Fell { was; now; _ } ->
                     now.strings <= was.strings && now.chars <= was.chars && now.units <= was.units && now.bools <= was.bools && now.derivable <= was.derivable && was <> now)
               (By_value.changes ~baseline:was now));
    ]
