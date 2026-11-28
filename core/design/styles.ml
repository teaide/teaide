type element = { key : string; where : string; text : string; box : box; styles : (string * string) list }
and box = { x : float; y : float; width : float; height : float }

type t = element list
type changed = { element : element; moved : box option; restyled : (string * (string * string)) list }
type diff = { changed : changed list; added : element list; removed : element list }

let make elements = List.fold_left (fun kept element -> if List.exists (fun (seen : element) -> seen.key = element.key) kept then kept else kept @ [ element ]) [] elements
let elements t = t

let of_json json =
  let open Yojson.Safe.Util in
  let text key item = Option.value ~default:"" (to_string_option (member key item)) in
  let number key item = Option.value ~default:0. (to_number_option (member key item)) in
  make
    (List.filter_map
       (fun item ->
         match text "key" item with
         | "" -> None
         | key ->
             let box = member "box" item in
             Some
               {
                 key;
                 where = text "where" item;
                 text = text "text" item;
                 box = { x = number "x" box; y = number "y" box; width = number "width" box; height = number "height" box };
                 styles =
                   (match member "styles" item with
                   | `Assoc pairs -> List.filter_map (fun (name, value) -> Option.map (fun value -> (name, value)) (to_string_option value)) pairs
                   | _ -> []);
               })
       (Option.value ~default:[] (to_option to_list (member "elements" json))))

let diff ~before ~after =
  let found key = List.find_opt (fun (element : element) -> element.key = key) in
  let changed =
    List.filter_map
      (fun (now : element) ->
        Option.bind (found now.key before) (fun (was : element) ->
            let delta = { x = now.box.x -. was.box.x; y = now.box.y -. was.box.y; width = now.box.width -. was.box.width; height = now.box.height -. was.box.height } in
            let moved = if List.exists (fun d -> Float.abs d > 0.5) [ delta.x; delta.y; delta.width; delta.height ] then Some delta else None in
            let names = List.sort_uniq compare (List.map fst was.styles @ List.map fst now.styles) in
            let value styles name = Option.value ~default:"" (List.assoc_opt name styles) in
            let restyled =
              List.filter_map
                (fun name -> match (value was.styles name, value now.styles name) with old, fresh when old = fresh -> None | old, fresh -> Some (name, (old, fresh)))
                names
            in
            match (moved, restyled) with None, [] -> None | _ -> Some { element = now; moved; restyled }))
      after
  in
  {
    changed;
    added = List.filter (fun (element : element) -> Option.is_none (found element.key before)) after;
    removed = List.filter (fun (element : element) -> Option.is_none (found element.key after)) before;
  }

let diff_json diff =
  let rounded value = `Float (Float.round (value *. 10.) /. 10.) in
  let named (element : element) = [ ("where", `String element.where); ("text", `String element.text) ] in
  let first n items = List.filteri (fun at _ -> at < n) items in
  `Assoc
    [
      ( "changed",
        `List
          (List.map
             (fun change ->
               `Assoc
                 (named change.element
                 @ Option.fold ~none:[]
                     ~some:(fun moved -> [ ("moved", `Assoc [ ("x", rounded moved.x); ("y", rounded moved.y); ("width", rounded moved.width); ("height", rounded moved.height) ]) ])
                     change.moved
                 @ [ ("styles", `Assoc (List.map (fun (name, (old, fresh)) -> (name, `List [ `String old; `String fresh ])) change.restyled)) ]))
             (first 40 diff.changed)) );
      ("added", `List (List.map (fun element -> `Assoc (named element)) (first 20 diff.added)));
      ("removed", `List (List.map (fun element -> `Assoc (named element)) (first 20 diff.removed)));
      ("counts", `Assoc [ ("changed", `Int (List.length diff.changed)); ("added", `Int (List.length diff.added)); ("removed", `Int (List.length diff.removed)) ]);
    ]

let at t ~x ~y =
  let depth (element : element) = List.length (String.split_on_char '/' element.key) in
  let inside (element : element) = x >= element.box.x && x <= element.box.x +. element.box.width && y >= element.box.y && y <= element.box.y +. element.box.height in
  Option.map
    (fun (deepest : element) ->
      let ancestors =
        List.filter (fun (element : element) -> element.key = deepest.key || String.starts_with ~prefix:(element.key ^ "/") deepest.key) t
        |> List.sort (fun a b -> compare (depth b) (depth a))
      in
      { Critic.where = deepest.where; chain = List.filteri (fun index _ -> index < 6) (List.map (fun (element : element) -> element.where) ancestors) })
    (List.fold_left
       (fun found (element : element) ->
         match (inside element, found) with
         | false, _ -> found
         | true, Some (kept : element) when depth kept >= depth element -> found
         | true, (Some _ | None) -> Some element)
       None t)
