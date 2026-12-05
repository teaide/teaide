open QCheck2

(** An edit of a file: lines put in before a line, or lines taken out from one. *)
type edit = Put of int * string list | Took of int * int

let file size = List.init size (fun at -> Printf.sprintf "let line_%d = %d" at at)
let text lines = String.concat "\n" lines ^ "\n"

let applied lines edits =
  List.fold_left
    (fun lines edit ->
      let size = List.length lines in
      match edit with
      | Put (at, added) ->
          let at = at mod (size + 1) in
          List.filteri (fun index _ -> index < at) lines @ added @ List.filteri (fun index _ -> index >= at) lines
      | Took (at, count) ->
          let at = at mod max 1 size in
          List.filteri (fun index _ -> index < at || index >= at + count) lines)
    lines edits

let hunk before after = { Protocol.file = "src/test.ml"; before; after }

let () =
  Pbt.run
    [
      Test.make ~name:"a hunk counts the + and - lines of a shortest line diff of its sides" ~count:(Pbt.count 500)
        ~print:Print.(pair (list string) (list string))
        Gen.(
          let line = oneof_list [ "a"; "b"; "c"; "d"; "" ] in
          pair (list_size (int_range 0 14) line) (list_size (int_range 0 14) line))
        (fun (before, after) ->
          let lcs a b =
            let a = Array.of_list a and b = Array.of_list b in
            let n = Array.length a and m = Array.length b in
            let table = Array.make_matrix (n + 1) (m + 1) 0 in
            for i = n - 1 downto 0 do
              for j = m - 1 downto 0 do
                table.(i).(j) <- (match String.equal a.(i) b.(j) with true -> 1 + table.(i + 1).(j + 1) | false -> max table.(i + 1).(j) table.(i).(j + 1))
              done
            done;
            table.(0).(0) in
          let side = function [] -> "" | lines -> text lines in
          let common = match (before, after) with [], _ | _, [] -> 0 | _ -> lcs before after in
          let counted = Staging.counted (hunk (side before) (side after)) in
          (counted.added = List.length after - common && counted.removed = List.length before - common)
          || Test.fail_reportf "+%d -%d, while a shortest diff is +%d -%d" counted.added counted.removed (List.length after - common) (List.length before - common));
      Test.make ~name:"lines only put into a file count as added and none removed, however far apart the places; lines only taken out, the other way"
        ~count:(Pbt.count 60)
        ~print:(fun (size, edits, _) -> Printf.sprintf "%d lines, %d edits" size (List.length edits))
        Gen.(
          triple (int_range 1 3000)
            (list_size (int_range 1 4) (pair (int_range 0 5000) (list_size (int_range 1 15) (map (Printf.sprintf "  assert_equal %d") nat))))
            (oneof_list [ `Put; `Took ]))
        (fun (size, edits, way) ->
          let base = file size in
          match way with
          | `Put ->
              let changed = applied base (List.map (fun (at, lines) -> Put (at, lines)) edits) in
              let put = List.length changed - size in
              let counted = Staging.counted (hunk (text base) (text changed)) in
              (counted.added = put && counted.removed = 0) || Test.fail_reportf "+%d -%d for %d lines put in" counted.added counted.removed put
          | `Took ->
              let changed = applied base (List.map (fun (at, lines) -> Took (at, List.length lines)) edits) in
              let took = size - List.length changed in
              let counted = Staging.counted (hunk (text base) (text changed)) in
              (counted.added = 0 && counted.removed = took) || Test.fail_reportf "+%d -%d for %d lines taken out" counted.added counted.removed took);
      Test.make ~name:"D87: run 3's test, 12 lines at line 2330 and one at 2386 of a 2,392-line file, is +13 -0 on the agent's row" ~count:1
        Gen.(pure ())
        (fun () ->
          let base = file 2379 in
          let changed = applied base [ Put (2373, [ "    \"option_list\" >:: test_option_list;" ]); Put (2329, List.init 12 (Printf.sprintf "  assert_equal %d")) ] in
          let row bodies =
            match Yojson.Safe.Util.to_list (List.assoc "staged" (Widgets.Rows.sources ~standing:(fun _ -> Widgets.Standing.Here) (List.mapi (fun at body -> { Protocol.seq = at + 1; ts = float_of_int at; session = Session_id "s"; body }) bodies))) with
            | [ staged ] -> (
                match Yojson.Safe.Util.(to_list (member "files" staged)) with
                | [ file ] -> Yojson.Safe.Util.(to_int (member "added" file), to_int (member "removed" file))
                | files -> Test.fail_reportf "%d files on one hunk" (List.length files))
            | rows -> Test.fail_reportf "%d staged rows for one diff" (List.length rows) in
          let diff = Protocol.Diff_id "d941" and agent = Protocol.Agent_id "a909" in
          let added, removed =
            row
              [
                Protocol.Agent_spawned { agent; goal = Goal_id "g895"; parent = None; task = "Add a test"; title = Some "Add a test"; role = None };
                Diff_staged { diff; author = By_agent agent; claim = "Add a test for option_list"; hunks = [ hunk (text base) (text changed) ]; unshown = None };
              ]
          in
          (List.length changed = 2392 && added = 13 && removed = 0) || Test.fail_reportf "+%d -%d on %d lines" added removed (List.length changed));
    ]
