open QCheck2

let path = Gen.(map (String.concat ":") (list_size (int_range 0 5) (oneof_list [ "/usr/bin"; "/bin"; ""; "/opt/homebrew/bin"; "/Users/p/.opam/default/bin"; "/tmp/fake" ])))

let () =
  Pbt.run
    [
      Test.make ~name:"the login PATH adds only what the core's PATH lacks, after it, each entry once" ~count:(Pbt.count 300) Gen.(pair path path)
        (fun (current, login) ->
          let entries text = List.filter (fun entry -> String.length entry > 0) (String.split_on_char ':' text) in
          let merged = entries (Login_path.merged ~current ~login) in
          let first = List.sort_uniq compare (entries current) in
          List.length merged = List.length (List.sort_uniq compare merged)
          && List.for_all (fun entry -> List.mem entry merged) (entries current @ entries login)
          && List.for_all (fun entry -> List.mem entry first) (List.filteri (fun index _ -> index < List.length first) merged));
    ]
