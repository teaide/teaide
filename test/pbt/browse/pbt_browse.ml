open QCheck2

let tags = [ "div"; "span"; "button"; "li"; "ul"; "section"; "a"; "p"; "o:p"; "x.y" ]
let ids = [ "main"; "save"; "publish"; "1bad"; "a b"; "x" ]
let classes = [ "card"; "primary"; "btn"; "css-1x2y3"; "row"; "is-active"; "a1b2c3d4" ]

let tree =
  Gen.(
    sized_size (int_range 1 6)
    @@ fix (fun self depth ->
           let element children =
             map3
               (fun tag id classes -> { Browse.Selector.tag; id; classes; children })
               (oneof_list tags)
               (option ~ratio:0.25 (oneof_list ids))
               (list_size (int_range 0 2) (oneof_list classes))
           in
           match depth with 0 -> element [] | _ -> bind (list_size (int_range 0 4) (self (depth - 1))) element))

let rec paths (node : Browse.Selector.node) = [] :: List.concat (List.mapi (fun index child -> List.map (fun path -> index :: path) (paths child)) node.children)

let rec inserted (node : Browse.Selector.node) at =
  match at with
  | [] -> { node with children = node.children @ [ { tag = "ins"; id = None; classes = []; children = [] } ] }
  | index :: rest -> { node with children = List.mapi (fun position child -> if position = index then inserted child rest else child) node.children }

let box =
  Gen.(
    map
      (fun (x, y, width, height) -> { Protocol.x = float_of_int x; y = float_of_int y; width = float_of_int width; height = float_of_int height })
      (quad (int_range 0 100) (int_range 0 100) (int_range 0 60) (int_range 0 60)))

let rec above shorter longer = match (shorter, longer) with [], _ :: _ -> true | a :: shorter, b :: longer when a = b -> above shorter longer | _ -> false

let () =
  Pbt.run
    [
      Test.make ~name:"a selector names its element and no other" ~count:(Pbt.count 500)
        ~print:(fun root -> Yojson.Safe.to_string (`List (List.map (fun path -> `String (Option.value ~default:"-" (Browse.Selector.make root path))) (paths root))))
        tree
        (fun root ->
          List.for_all
            (fun path ->
              match Browse.Selector.make root path with
              | Some selector -> Browse.Selector.matches root selector = [ path ] || Test.fail_reportf "%s matched %d elements" selector (List.length (Browse.Selector.matches root selector))
              | None -> false)
            (paths root));
      Test.make ~name:"a selector is stable: an element added at the end of any list of children changes no other element's selector" ~count:(Pbt.count 500)
        Gen.(bind tree (fun root -> map (fun at -> (root, at)) (oneof_list (paths root))))
        (fun (root, at) ->
          let grown = inserted root at in
          List.for_all (fun path -> Browse.Selector.make root path = Browse.Selector.make grown path) (paths root));
      Test.make ~name:"a selector never uses an id or a class that is not a plain identifier or looks generated" ~count:(Pbt.count 300) tree (fun root ->
          List.for_all
            (fun path ->
              let selector = Option.value ~default:"" (Browse.Selector.make root path) in
              not (List.exists (fun bad -> String.length bad > 0 && (try ignore (Str.search_forward (Str.regexp_string bad) selector 0); true with Not_found -> false)) [ "#1bad"; "#a b"; ".css-1x2y3"; ".a1b2c3d4" ]))
            (paths root));
      Test.make ~name:"every step of a selector is one a browser reads" ~count:(Pbt.count 300) tree (fun root ->
          let plain = Str.regexp {|^\(:root\|\(div\|span\|button\|li\|ul\|section\|a\|p\)?\([#.][a-zA-Z_-][a-zA-Z0-9_-]*\)*\(:nth-\(of-type\|child\)([1-9][0-9]*)\)?\)$|} in
          List.for_all
            (fun path ->
              let selector = Option.get (Browse.Selector.make root path) in
              List.for_all (fun step -> Str.string_match plain step 0 || Test.fail_reportf "%s in %s" step selector) (Str.split (Str.regexp_string " > ") selector))
            (paths root));
      Test.make ~name:"a band takes exactly the outermost elements wholly inside it, in document order, once each" ~count:(Pbt.count 500)
        Gen.(pair box (bind tree (fun root -> flatten_list (List.map (fun path -> map (fun box -> { Browse.Region.path; box }) box) (paths root)))))
        (fun (band, elements) ->
          let inside (element : Browse.Region.element) =
            element.box.width > 0. && element.box.height > 0. && element.box.x >= band.x && element.box.y >= band.y
            && element.box.x +. element.box.width <= band.x +. band.width
            && element.box.y +. element.box.height <= band.y +. band.height
          in
          let within = List.filter inside elements in
          let outermost = List.filter (fun element -> not (List.exists (fun other -> above other.Browse.Region.path element.Browse.Region.path) within)) within in
          let taken = Browse.Region.taken ~band elements in
          List.map (fun (element : Browse.Region.element) -> element.path) taken = List.sort compare (List.map (fun (element : Browse.Region.element) -> element.path) outermost)
          && List.for_all inside taken
          && List.for_all (fun element -> List.exists (fun (top : Browse.Region.element) -> top.path = element.Browse.Region.path || above top.path element.path) taken) within);
      Test.make ~name:"a hand's queue keeps all it did: the whole distance scrolled, every press, key and word in order, and the last place before each" ~count:(Pbt.count 500)
        ~print:Print.(list (fun input -> Yojson.Basic.to_string (Protocol.browser_input_to_json input)))
        Gen.(
          let at = map float_of_int (int_range 0 900) in
          list_size (int_range 0 60)
            (oneof_weighted
               [
                 (6, map2 (fun (x, y) (dx, dy) -> Protocol.Input_wheel { x; y; dx; dy }) (pair at at) (pair at at));
                 (4, map2 (fun x y -> Protocol.Input_move { x; y }) at at);
                 (1, map2 (fun x y -> Protocol.Input_down { x; y }) at at);
                 (1, map2 (fun x y -> Protocol.Input_up { x; y }) at at);
                 (1, map (fun key -> Protocol.Input_key { key }) (oneof_list [ "Enter"; "a" ]));
                 (1, map (fun edit -> Protocol.Input_edit { edit }) (oneof_list [ Protocol.Edit_select_all; Edit_undo; Edit_redo ]));
               ]))
        (fun did ->
          let rec told hand = Option.fold ~none:[] ~some:(fun (first, rest) -> first :: told rest) (Browse.Hand.next hand) in
          let queued = told (List.fold_left (fun hand input -> Browse.Hand.add input hand) Browse.Hand.still did) in
          let distance = List.fold_left (fun (dx, dy) input -> match input with Protocol.Input_wheel wheel -> (dx +. wheel.dx, dy +. wheel.dy) | _ -> (dx, dy)) (0., 0.) in
          let rec ends = function
            | Protocol.Input_wheel _ :: (Protocol.Input_wheel _ :: _ as rest) | Input_move _ :: (Input_move _ :: _ as rest) -> ends rest
            | Input_wheel { x; y; _ } :: rest -> Protocol.Input_wheel { x; y; dx = 0.; dy = 0. } :: ends rest
            | input :: rest -> input :: ends rest
            | [] -> []
          in
          distance queued = distance did
          && ends queued = ends did
          && List.length queued = List.length (ends did));
      Test.make ~name:"a window's viewport is the window itself when a page can be read at that size, and the nearest such size otherwise" ~count:(Pbt.count 500)
        ~print:Print.(pair int int)
        Gen.(pair (int_range (-100) 4000) (int_range (-100) 3000))
        (fun (width, height) ->
          let made = Browse.Viewport.of_window ~width ~height in
          let nearest least most asked given = if asked < least then given = least else if asked > most then given = most else given = asked in
          nearest 320 2560 width made.width && nearest 240 1600 height made.height);
      Test.make ~name:"a region's bounds hold every element and touch each side" ~count:(Pbt.count 300)
        Gen.(list_size (int_range 1 8) box)
        (fun boxes ->
          let elements = List.mapi (fun at box -> { Browse.Region.path = [ at ]; box }) boxes in
          match Browse.Region.bounds elements with
          | None -> false
          | Some around ->
              List.for_all
                (fun (box : Protocol.browser_box) -> box.x >= around.x && box.y >= around.y && box.x +. box.width <= around.x +. around.width && box.y +. box.height <= around.y +. around.height)
                boxes
              && List.exists (fun (box : Protocol.browser_box) -> box.x = around.x) boxes
              && List.exists (fun (box : Protocol.browser_box) -> box.y = around.y) boxes
              && List.exists (fun (box : Protocol.browser_box) -> box.x +. box.width = around.x +. around.width) boxes
              && List.exists (fun (box : Protocol.browser_box) -> box.y +. box.height = around.y +. around.height) boxes);
    ]
