open QCheck2

type shade = Light [@name "light"] | Dark [@name "dark"] | High_contrast [@name "high-contrast"] [@@deriving json] [@@compact_variants]

let shades = [ Light; Dark; High_contrast ]

let () =
  let word = Gen.(string_size ~gen:(oneof_list (List.init 26 (fun at -> Char.chr (Char.code 'a' + at)) @ [ '-'; ' ' ])) (int_range 0 14)) in
  Pbt.run
    [
      Test.make ~name:"a word said by a variant's codec reads back as the same constructor" ~count:(Pbt.count 100) ~print:(fun _ -> "a shade")
        (Gen.oneof_list shades) (fun shade -> Derived.Word.read shade_of_json (Derived.Word.said shade_to_json shade) = Some shade);
      Test.make ~name:"any other word reads as none, never an exception" ~count:(Pbt.count 300) ~print:Fun.id word (fun text ->
          match Derived.Word.read shade_of_json text with
          | Some shade -> String.equal (Derived.Word.said shade_to_json shade) text
          | None -> not (List.exists (fun shade -> String.equal (Derived.Word.said shade_to_json shade) text) shades));
    ]
