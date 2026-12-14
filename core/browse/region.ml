type element = { path : Selector.path; box : Protocol.browser_box }

let taken ~(band : Protocol.browser_box) elements =
  let held (box : Protocol.browser_box) =
    box.width > 0. && box.height > 0. && box.x >= band.x && box.y >= band.y && box.x +. box.width <= band.x +. band.width && box.y +. box.height <= band.y +. band.height
  in
  let inside = List.filter (fun element -> held element.box) elements in
  let rec strictly_above above below = match (above, below) with [], _ :: _ -> true | a :: above, b :: below when a = b -> strictly_above above below | _ -> false in
  List.sort_uniq (fun first second -> compare first.path second.path)
    (List.filter (fun element -> not (List.exists (fun other -> strictly_above other.path element.path) inside)) inside)

let bounds elements =
  Option.map
    (fun (left, top, right, bottom) -> { Protocol.x = left; y = top; width = right -. left; height = bottom -. top })
    (List.fold_left
       (fun around ({ box; _ } : element) ->
         let right = box.x +. box.width and bottom = box.y +. box.height in
         Some
           (Option.fold ~none:(box.x, box.y, right, bottom)
              ~some:(fun (left, top, far, low) -> (Float.min left box.x, Float.min top box.y, Float.max far right, Float.max low bottom))
              around))
       None elements)
