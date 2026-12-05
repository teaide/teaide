open QCheck2
open Geometry

let pane index =
  Gen.(
    map4
      (fun extent least ceiling fold : Split.pane -> { key = Printf.sprintf "p%d" index; extent; least; ceiling; fold })
      (oneof [ map (fun pixels -> Split.Pixels pixels) (int_range 0 600); map (fun weight -> Split.Share weight) (int_range 1 4) ])
      (int_range 0 300)
      (oneof [ return Split.Unbounded; map (fun top -> Split.Bounded top) (int_range 0 900) ])
      (oneof_weighted [ (5, return Split.Open); (1, return Split.Shut) ]))

let panes = Gen.(int_range 1 6 >>= fun count -> flatten_list (List.init count pane))

let floor_of (pane : Split.pane) = max 0 pane.least
let top_of (pane : Split.pane) = match pane.ceiling with Bounded top -> Some (max (floor_of pane) top) | Unbounded -> None
let shown panes = List.filter (fun (pane : Split.pane) -> pane.fold = Open) panes
let total sizes = List.fold_left (fun sum (_, size) -> sum + size) 0 sizes

let feasible length panes =
  let shown = shown panes in
  List.fold_left (fun sum pane -> sum + floor_of pane) 0 shown <= length
  && List.exists (fun pane -> top_of pane = None) shown
     || List.fold_left (fun sum pane -> sum + Option.value ~default:0 (top_of pane)) 0 shown >= length
        && List.fold_left (fun sum pane -> sum + floor_of pane) 0 shown <= length

let bounded panes sizes =
  List.for_all
    (fun (pane : Split.pane) ->
      let size = List.assoc pane.key sizes in
      match pane.fold with
      | Shut -> size = 0
      | Open -> size >= floor_of pane && Option.fold ~none:true ~some:(fun top -> size <= top) (top_of pane))
    panes

let keyed panes sizes = List.map fst sizes = List.map (fun (pane : Split.pane) -> pane.key) panes

let setup = Gen.(pair (int_range 0 3000) panes)
let print = Print.(pair int (fun panes -> String.concat "; " (List.map (fun (pane : Split.pane) -> pane.key) panes)))

let shuffled =
  Gen.(
    pair setup (list_size (int_range 0 10) (pair nat_small nat_small))
    |> map (fun ((length, panes), swaps) ->
           let array = Array.of_list panes in
           List.iter
             (fun (one, other) ->
               let one = one mod Array.length array and other = other mod Array.length array in
               let kept = array.(one) in
               array.(one) <- array.(other);
               array.(other) <- kept)
             swaps;
           (length, panes, Array.to_list array)))

let () =
  Pbt.run
    [
      Test.make ~name:"solved sizes stay within each pane's bounds and add up to the length when the bounds allow it"
        ~count:(Pbt.count 2000) ~print setup (fun (length, panes) ->
          let sizes = Split.solve ~length panes ~kept:[] in
          keyed panes sizes && bounded panes sizes && ((not (feasible length panes)) || total sizes = length));
      Test.make ~name:"sizes the person kept are solved again to themselves (a reload keeps them)" ~count:(Pbt.count 2000) ~print setup
        (fun (length, panes) ->
          let sizes = Split.solve ~length panes ~kept:[] in
          (not (feasible length panes)) || Split.solve ~length panes ~kept:sizes = sizes);
      Test.make ~name:"a drag keeps the total and every bound, and a reload after it restores the dragged sizes"
        ~count:(Pbt.count 2000)
        ~print:Print.(triple print int int)
        Gen.(triple setup (int_range 0 5) (int_range (-1200) 1200))
        (fun ((length, panes), handle, by) ->
          let sizes = Split.solve ~length panes ~kept:[] in
          let dragged = Split.drag panes sizes ~handle ~by in
          (not (feasible length panes))
          || total dragged = total sizes && bounded panes dragged && keyed panes dragged
             && Split.solve ~length panes ~kept:dragged = dragged);
      Test.make ~name:"a drag moves the handle by as much as the bounds allow, toward where it was pulled" ~count:(Pbt.count 2000)
        ~print:Print.(triple print int int)
        Gen.(triple setup (int_range 0 5) (int_range (-1200) 1200))
        (fun ((length, panes), handle, by) ->
          let sizes = Split.solve ~length panes ~kept:[] in
          let dragged = Split.drag panes sizes ~handle ~by in
          let before sizes =
            List.fold_left ( + ) 0 (List.filteri (fun index _ -> index <= handle) (List.map (fun (pane : Split.pane) -> List.assoc pane.key sizes) (shown panes)))
          in
          let moved = before dragged - before sizes in
          (not (feasible length panes)) || (if by >= 0 then moved >= 0 && moved <= by else moved <= 0 && moved >= by));
      Test.make ~name:"a pane keeps its size by key when the program reorders the panes" ~count:(Pbt.count 2000)
        ~print:Print.(triple int (fun _ -> "panes") (fun _ -> "reordered"))
        shuffled
        (fun (length, panes, reordered) ->
          let sizes = Split.solve ~length panes ~kept:[] in
          let again = Split.solve ~length reordered ~kept:sizes in
          (not (feasible length panes)) || List.for_all (fun (key, size) -> List.assoc key again = size) sizes);
      Test.make ~name:"before the person sizes them, the shares are as wide as the widest dock, unless bounds forbid it"
        ~count:(Pbt.count 2000) ~print setup (fun (length, panes) ->
          let sizes = Split.solve ~length panes ~kept:[] in
          let open_ = shown panes in
          let size (pane : Split.pane) = List.assoc pane.key sizes in
          let docks = List.filter (fun (pane : Split.pane) -> match pane.extent with Pixels _ -> true | Share _ -> false) open_ in
          let shares = List.filter (fun (pane : Split.pane) -> match pane.extent with Share _ -> true | Pixels _ -> false) open_ in
          let widest = List.fold_left (fun most pane -> max most (size pane)) 0 docks in
          let shared = List.fold_left (fun sum pane -> sum + size pane) 0 shares in
          (not (feasible length panes))
          || shares = []
          || shared + List.length docks >= widest
          || List.exists (fun pane -> size pane = widest && size pane <= floor_of pane) docks
          || List.exists (fun pane -> Option.fold ~none:false ~some:(fun top -> size pane >= top) (top_of pane)) shares);
      Test.make ~name:"a pane the program adds takes room from the shares and leaves the person's other sizes in their bounds"
        ~count:(Pbt.count 1000) ~print
        Gen.(pair (int_range 0 3000) panes)
        (fun (length, panes) ->
          let sizes = Split.solve ~length panes ~kept:[] in
          let added : Split.pane = { key = "new"; extent = Pixels 120; least = 0; ceiling = Unbounded; fold = Open } in
          let grown = panes @ [ added ] in
          let again = Split.solve ~length grown ~kept:sizes in
          keyed grown again && bounded grown again && ((not (feasible length grown)) || total again = length));
    ]
