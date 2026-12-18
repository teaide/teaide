open QCheck2

let files =
  let line = Gen.(oneof_list [ ""; "   "; "const a = 1;"; "port.send(x);"; "  }" ]) in
  Gen.(
    list_size (int_range 0 6)
      (pair (map (fun n -> "shell/www/f" ^ string_of_int n ^ ".js") (int_range 0 9)) (map (String.concat "\n") (list_size (int_range 0 12) line))))
  |> Gen.map (List.sort_uniq (fun (a, _) (b, _) -> compare a b))

let print = Print.(list (pair string string))

let () =
  Pbt.run
    [
      Test.make ~name:"the same sources move nothing" ~count:(Pbt.count 300) ~print files (fun sources ->
          Js_lines.changes ~baseline:(Js_lines.counted sources) (Js_lines.counted sources) = []);
      Test.make ~name:"a baseline reads back as it was written" ~count:(Pbt.count 300) ~print files (fun sources ->
          let counts = Js_lines.counted sources in
          Result.map (fun read -> Js_lines.changes ~baseline:read counts) (Js_lines.baseline (Js_lines.to_baseline counts)) = Ok []);
      Test.make ~name:"one more line in a file rises that file alone, by one" ~count:(Pbt.count 300) ~print files (fun sources ->
          let grown = ("shell/www/grown.js", "x();") :: List.map (fun (file, text) -> (file, text ^ "\ny();")) sources in
          let changes = Js_lines.changes ~baseline:(Js_lines.counted sources) (Js_lines.counted grown) in
          List.length changes = List.length sources + 1
          && List.for_all (function Js_lines.Rose { was; now; _ } -> now = was + 1 | Fell _ -> false) changes);
    ]
