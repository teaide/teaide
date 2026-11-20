open QCheck2

let day = Gen.map3 (fun year month date -> Printf.sprintf "%04d-%02d-%02d" year month date) (Gen.int_range 2015 2026) (Gen.int_range 1 12) (Gen.int_range 1 28)
let path = Gen.map (String.concat "/") (Gen.list_size (Gen.int_range 1 3) (Gen.oneof_list [ "src"; "a b"; "dream.ml"; "é😀.ml"; "test"; "x-y_z.eml.ml" ]))
let commit = Gen.map2 (fun day files -> { Git.day; files }) day (Gen.list_size (Gen.int_range 0 4) path)

let printed touches =
  String.concat "" (List.map (fun (touch : Git.touch) -> "\x1e" ^ touch.day ^ "\n" ^ match touch.files with [] -> "" | files -> "\n" ^ String.concat "\n" files ^ "\n") touches)

let touches_round_trip =
  Test.make ~name:"git log --name-only is read back as each commit's day and files" ~count:(Pbt.count 500) ~print:printed
    (Gen.list_size (Gen.int_range 0 20) commit)
    (fun touches -> Git.touches (printed touches) = touches)

let () = Pbt.run [ touches_round_trip ]
