open QCheck2

let line = Gen.(map (String.concat " ") (list_size (int_range 1 4) (oneof_list [ "File"; "lib/a.ml,"; "line"; "12:"; "Error:"; "Program"; "rocq"; "not"; "found"; "warning"; "20:47:48.710"; "[37149]" ])))
let output = Gen.(map (String.concat "\n") (list_size (int_range 1 6) line))
let renumbered = String.map (function '0' .. '9' -> '7' | other -> other)

let () =
  Pbt.run
    [
      Test.make ~name:"a check that fails the same way without the edit, numbers aside, already failed" ~count:(Pbt.count 300)
        Gen.(pair (int_range 1 125) output)
        (fun (code, out) ->
          match Baseline.judged ~edited:{ code; out = renumbered out } ~plain:{ code; out } with
          | Already_fails { first } -> first = Baseline.first { code; out = renumbered out }
          | Missing _ | Worse -> false);
      Test.make ~name:"a new line or another code is the edit's doing" ~count:(Pbt.count 300)
        Gen.(triple (int_range 1 125) output (oneof_list [ `New_line; `Other_code ]))
        (fun (code, out, change) ->
          let edited : Baseline.run =
            match change with
            | `New_line -> { code; out = out ^ "\nFile \"lib/b.ml\", line 3: Error: Syntax error" }
            | `Other_code -> { code = code + 1; out }
          in
          Baseline.judged ~edited ~plain:{ code; out } = Worse);
      Test.make ~name:"a program the shell cannot find is missing, never the edit's doing, and needs no baseline" ~count:(Pbt.count 100) output (fun out ->
          Baseline.unfound { code = 127; out } = Some (Missing { first = Baseline.first { code = 127; out } })
          && Baseline.unfound { code = 1; out } = None);
      Test.make ~name:"the first line shown says error when one does, else it is the first line" ~count:(Pbt.count 300) output (fun out ->
          let shown = Baseline.first { code = 1; out } in
          match List.filter (fun line -> String.trim line <> "") (String.split_on_char '\n' out) with
          | [] -> shown = ""
          | lines -> List.mem shown (List.map String.trim lines));
    ]
