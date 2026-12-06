open QCheck2

type piece = { line : string; own : int; style : int; div : int; span : int; title : int; by_property : int; unsized : int }

let pieces =
  [
    { line = "    Html.div [ class \"wb-row\" ] []"; own = 1; style = 0; div = 1; span = 0; title = 0; by_property = 0; unsized = 0 };
    { line = "    Html.span [ class \"cds--type-label-01\" ] [ Html.text \"x\" ]"; own = 0; style = 0; div = 0; span = 1; title = 0; by_property = 0; unsized = 0 };
    { line = "    Html.node \"cds-tag\" [ class \"cds--tag cds--tag--sm\" ] []"; own = 0; style = 0; div = 0; span = 0; title = 0; by_property = 0; unsized = 1 };
    { line = "    Html.node \"cds-button\" (attribute \"kind\" \"ghost\" :: [ attribute \"size\" (sizeName size) ]) []"; own = 0; style = 0; div = 0; span = 0; title = 0; by_property = 0; unsized = 0 };
    { line = "    Html.node \"cds-button\" [ attribute \"kind\" \"ghost\" ] [ Html.node \"cds-tag\" [ attribute \"size\" \"sm\" ] [] ]"; own = 0; style = 0; div = 0; span = 0; title = 0; by_property = 0; unsized = 1 };
    { line = "    Html.node \"div\" [ class \"cds--grid wb-grid\" ] []"; own = 1; style = 0; div = 1; span = 0; title = 0; by_property = 0; unsized = 0 };
    { line = "    Html.p [ class (\"wb-\" ++ name), Html.Attributes.style \"gap\" \"4px\" ] []"; own = 1; style = 1; div = 0; span = 0; title = 0; by_property = 0; unsized = 0 };
    { line = "    Html.p [ attribute \"style\" \"gap: 4px\", attribute \"class\" \"x\" ] []"; own = 1; style = 1; div = 0; span = 0; title = 0; by_property = 0; unsized = 0 };
    { line = "    Html.text \"class \\\"wb-row\\\" Html.div\""; own = 0; style = 0; div = 0; span = 0; title = 0; by_property = 0; unsized = 0 };
    { line = "    -- Html.div [ class \"wb-row\" ]"; own = 0; style = 0; div = 0; span = 0; title = 0; by_property = 0; unsized = 0 };
    { line = "    {- Html.span [ style \"a\" \"b\" ] -} Html.text \"\""; own = 0; style = 0; div = 0; span = 0; title = 0; by_property = 0; unsized = 0 };
    { line = "    Html.ul [ Html.Attributes.classList [ ( \"a\", True ) ] ] [ Html.text \"'\" ]"; own = 1; style = 0; div = 0; span = 0; title = 0; by_property = 0; unsized = 0 };
    { line = "    Html.p [ attribute \"title\" \"x\", Html.Attributes.title \"y\" ] []"; own = 0; style = 0; div = 0; span = 0; title = 2; by_property = 0; unsized = 0 };
    { line = "    Html.node \"cds-tag\" [ property \"title\" (Encode.string words.title) ] []"; own = 0; style = 0; div = 0; span = 0; title = 1; by_property = 1; unsized = 1 };
    { line = "    Html.node \"x\" [ attribute \"slot\" \"title\" ] [ Html.text words.title, Html.text (Notices.title n) ]"; own = 0; style = 0; div = 0; span = 0; title = 0; by_property = 0; unsized = 0 };
    { line = "    Decode.field \"title\" Decode.string |> Html.text \"attribute \\\"title\\\"\""; own = 0; style = 0; div = 0; span = 0; title = 0; by_property = 0; unsized = 0 };
  ]

let source chosen =
  "module View exposing (view)\n\nview : Html msg\nview =\n" ^ String.concat "\n" (List.map (fun piece -> piece.line) chosen)

let tally field chosen = List.fold_left (fun sum piece -> sum + field piece) 0 chosen

let counted chosen = Law0.view [] ~file:"src/View.elm" (source chosen)

let () =
  let views = Gen.(list_size (int_range 0 30) (oneof_list pieces)) in
  Pbt.run
    [
      Test.make ~name:"a view's own classes, styles, divs, spans, native titles and unsized components are counted, never inside a comment or a string"
        ~count:(Pbt.count 300) ~print:source views (fun chosen ->
          let counts = counted chosen in
          List.for_all
            (fun (metric, field) -> Law0.total metric counts = tally field chosen)
            [
              (Law0.Own_class, fun piece -> piece.own);
              (Law0.Style, fun piece -> piece.style);
              (Law0.Div, fun piece -> piece.div);
              (Law0.Span, fun piece -> piece.span);
              (Law0.Title, fun piece -> piece.title);
              (Law0.Unsized, fun piece -> piece.unsized);
            ]);
      Test.make ~name:"the counts against themselves hold, one more own class rises, one fewer is stale"
        ~count:(Pbt.count 300) ~print:source views (fun chosen ->
          let counts = counted chosen in
          let more = counted (List.hd pieces :: chosen) in
          Law0.changes ~baseline:counts counts = []
          && (match Law0.changes ~baseline:counts more with
             | [ Law0.Rose { metric = Own_class; _ }; Law0.Rose { metric = Div; _ } ] -> true
             | _ -> false)
          && List.for_all (function Law0.Fell _ -> true | Law0.Rose _ -> false) (Law0.changes ~baseline:more counts));
      Test.make ~name:"a baseline written from counts reads back as the same counts" ~count:(Pbt.count 200) ~print:source views
        (fun chosen ->
          let counts = counted chosen in
          Result.map (fun read -> Law0.changes ~baseline:read counts) (Law0.baseline (Law0.to_baseline counts)) = Ok []);
      Test.make ~name:"an allowed module or function is not counted, the rest of the file still is" ~count:(Pbt.count 200)
        ~print:source views (fun chosen ->
          let text = source chosen ^ "\n\nother : Html msg\nother =\n    Html.div [ class \"wb-x\" ] []\n" in
          match Law0.allowances "function View.elm view\n" with
          | Ok allowances ->
              let counts = Law0.view allowances ~file:"src/View.elm" text in
              Law0.total Own_class counts = 1 && Law0.total Div counts = 1
          | Error _ -> false);
      Test.make ~name:"every line of a sheet is counted outside comments, and none of an admitted sheet"
        ~count:(Pbt.count 200)
        Gen.(list_size (int_range 0 30) (oneof_list [ (".a { color: red; }", 1); ("", 0); ("/* a note */", 0); ("/* a\n b */ .c {}", 1); ("  ", 0) ]))
        (fun rules ->
          let sheet = String.concat "\n" (List.map fst rules) in
          match Law0.allowances "sheet home.css\n" with
          | Ok allowances ->
              Law0.total Css (Law0.css allowances ~file:"www/shell.css" sheet) = tally snd rules
              && Law0.total Css (Law0.css allowances ~file:"www/home.css" sheet) = 0
          | Error _ -> false);
      Test.make ~name:"a native title is counted in an allowed module too, and through an exposing import; a property there is not"
        ~count:(Pbt.count 100) ~print:source views (fun chosen ->
          let text =
            "module View exposing (view)\n\nimport Html.Attributes exposing (class, title)\n\n" ^ source chosen
            ^ "\n\nother =\n    Html.p [ attribute \"title\" \"x\", property \"title\" (Encode.string \"y\") ] []\n"
          in
          match Law0.allowances "module View.elm\n" with
          | Ok allowances -> Law0.total Title (Law0.view allowances ~file:"src/View.elm" text) = 2 + tally (fun piece -> piece.title - piece.by_property) chosen
          | Error _ -> false);
    ]
