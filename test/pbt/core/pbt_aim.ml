open QCheck2

let name text = Option.get (Widgets.Layer.Name.parsed text)
let pool = [ "ShopTables"; "Snake"; "Game2048"; "TodoList"; "SqliteTables"; "Weather"; "PrChecks" ]

let plain =
  [
    "show"; "the"; "rows"; "bigger"; "colours"; "faster"; "with"; "for"; "please"; "dark"; "mode"; "chart"; "loop"; "сделай"; "красивее"; "крупнее";
    "темнее"; "быстрее"; "особые"; "цвета"; "and"; "also"; "добавь"; "нужно";
  ]

let pointing = [ "it"; "its"; "this"; "that"; "его"; "её"; "ее"; "это"; "этот"; "эту"; "него"; "нём"; "нем" ]
let mentions widget = Self.Names.words (Self.Names.of_module (Widgets.Layer.Name.to_string widget)) @ [ String.lowercase_ascii (Widgets.Layer.Name.to_string widget) ]
let kept = Gen.(map (fun names -> List.map name (List.sort_uniq compare names)) (list_size (int_range 0 5) (oneof_list pool)))
let print_names names = String.concat ", " (List.map Widgets.Layer.Name.to_string names)

let print_reach (reach : Widgets.Aim.reach) =
  Printf.sprintf "kept [%s], made %s, opened [%s]" (print_names reach.kept)
    (Option.fold ~none:"none" ~some:Widgets.Layer.Name.to_string reach.made)
    (print_names reach.opened)

let words_without avoided = Gen.(map (String.concat " ") (list_size (int_range 1 8) (oneof_list (List.filter (fun word -> not (List.mem word avoided)) plain))))

let () =
  let count = Pbt.count 300 in
  Pbt.run
    [
      Test.make ~name:"an ask with no widget in the conversation, none named and none open never changes one" ~count
        ~print:(fun ((reach : Widgets.Aim.reach), words) -> print_reach reach ^ " / " ^ words)
        Gen.(
          bind kept (fun kept ->
              map
                (fun words -> ({ Widgets.Aim.kept; made = None; opened = [] }, words))
                (words_without (List.concat_map mentions kept @ pointing))))
        (fun (reach, words) -> match Widgets.Aim.read reach words with Fresh _ -> true | Change _ | Unsure _ -> false);
      Test.make ~name:"a follow-up in the widget's chat updates that widget without needing its module name" ~count
        Gen.(pair (oneof_list pool) (words_without pointing))
        (fun (module_name, words) ->
          let widget = name module_name in
          Widgets.Aim.read { kept = [ widget ]; made = Some widget; opened = [] } words = Change { widget; because = In_chat });
      Test.make ~name:"an ask that names a kept widget, asking for no new one, changes that widget" ~count
        ~print:(fun ((reach : Widgets.Aim.reach), words) -> print_reach reach ^ " / " ^ words)
        Gen.(
          bind (oneof_list pool) (fun named ->
              map2
                (fun (before, after) opened -> ({ Widgets.Aim.kept = [ name named ]; made = None; opened }, before ^ " " ^ named ^ " " ^ after))
                (pair (words_without pointing) (words_without pointing))
                (oneof [ return []; return [ name named ] ])))
        (fun (reach, words) ->
          match (Widgets.Aim.read reach words, reach.kept) with
          | Change { widget; because = Named }, [ named ] -> widget = named
          | (Change _ | Fresh _ | Unsure _), _ -> false);
      Test.make ~name:"an ask for a widget makes a new one, whatever is open, made or named" ~count
        ~print:(fun ((reach : Widgets.Aim.reach), words) -> print_reach reach ^ " / " ^ words)
        Gen.(
          bind kept (fun kept ->
              map3
                (fun opening rest opened -> ({ Widgets.Aim.kept; made = List.nth_opt kept 0; opened }, opening ^ " " ^ rest))
                (oneof_list
                   [ "make a widget that"; "build a widget with"; "create a new widget for"; "another widget with"; "сделай виджет который"; "сделай виджет с"; "создай виджет"; "новый виджет"; "ещё один виджет" ])
                (map (String.concat " ") (list_size (int_range 0 6) (oneof_list (plain @ pointing @ pool))))
                (oneof [ return []; map (fun widget -> [ widget ]) (oneof_list (name "Snake" :: kept)) ])))
        (fun (reach, words) -> match Widgets.Aim.read reach words with Fresh Asks_new -> true | Fresh (Opening | Names_none) | Change _ | Unsure _ -> false);
      Test.make ~name:"the maintainer's asks after ShopTables was made and is open make new widgets; 'make it prettier' changes it" ~count:1
        ~print:(fun _ -> "D109")
        Gen.unit
        (fun () ->
          let reach = { Widgets.Aim.kept = [ name "ShopTables" ]; made = Some (name "ShopTables"); opened = [ name "ShopTables" ] } in
          let fresh words = match Widgets.Aim.read reach words with Fresh _ -> true | Change _ | Unsure _ -> false in
          fresh "сделай виджет с летающими частицами, которые разлетаются от курсора"
          && fresh "сделай виджет который рисует треигольник на канвасе"
          && fresh "a widget that draws a triangle on a canvas"
          && (match Widgets.Aim.read reach "make it prettier and add a loop" with Change { because = Pointed; _ } -> true | Change _ | Fresh _ | Unsure _ -> false)
          && match Widgets.Aim.read { reach with made = None; opened = [] } "make it prettier" with Fresh Names_none -> true | Fresh _ | Change _ | Unsure _ -> false);
      Test.make ~name:"a name derived from an ask is a widget name, none of the taken, with no word only earlier turns had" ~count
        ~print:(fun (ask, earlier, taken) -> Printf.sprintf "ask %S, earlier %S, taken [%s]" ask earlier (print_names taken))
        Gen.(
          triple
            (map (String.concat " ") (list_size (int_range 0 8) (oneof_list [ "сделай"; "виджет"; "с"; "летающими"; "частицами"; "make"; "a"; "widget"; "particles"; "cursor"; "triangle"; "canvas"; "рисует"; "треугольник"; "2048"; "который" ])))
            (map (String.concat " ") (list_size (int_range 0 8) (oneof_list [ "shop"; "tables"; "sqlite"; "database"; "orders"; "local"; "connects" ])))
            (map (fun names -> List.map name (List.sort_uniq compare names)) (list_size (int_range 0 6) (oneof_list [ "Widget"; "Particles"; "LetayushchimiChastitsami"; "ParticlesCursor"; "Triangle"; "Widget2048"; "Particles2" ]))))
        (fun (ask, earlier, taken) ->
          let derived = Widgets.Layer.Name.derived ask ~taken in
          let shown = String.lowercase_ascii (Widgets.Layer.Name.to_string derived) in
          let contains piece =
            let n = String.length piece in
            let rec at i = i + n <= String.length shown && (String.sub shown i n = piece || at (i + 1)) in
            at 0
          in
          Widgets.Layer.Name.parsed (Widgets.Layer.Name.to_string derived) = Some derived
          && (not (List.mem derived taken))
          && List.for_all (fun word -> List.mem word (Self.Names.words ask) || not (contains word)) (Self.Names.words earlier));
    ]
