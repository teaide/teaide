type extent = Pixels of int | Share of int
type fold = Open | Shut
type ceiling = Bounded of int | Unbounded
type pane = { key : string; extent : extent; least : int; ceiling : ceiling; fold : fold }
type sizes = (string * int) list

(** Which way pixels move into or out of a pane. *)
type way = Grow | Shrink

let floor_of pane = max 0 pane.least
let top_of pane = match pane.ceiling with Bounded top -> Some (max (floor_of pane) top) | Unbounded -> None
let room pane size = function Grow -> Option.fold ~none:max_int ~some:(fun top -> top - size) (top_of pane) | Shrink -> size - floor_of pane
let size_of sizes pane = Option.value ~default:0 (List.assoc_opt pane.key sizes)
let visible panes = List.filter (fun pane -> pane.fold = Open) panes

let solve ~length panes ~kept =
  let total sizes = List.fold_left (fun sum (_, size) -> sum + size) 0 sizes in
  let spread panes ~weight sizes amount =
    let way = if amount >= 0 then Grow else Shrink in
    let rec round sizes left =
      let able = List.filter (fun pane -> weight pane > 0 && room pane (size_of sizes pane) way > 0) panes in
      let weights = List.fold_left (fun sum pane -> sum + weight pane) 0 able in
      if left = 0 || weights = 0 then sizes
      else
        let floors = List.map (fun pane -> (pane, left * weight pane / weights)) able in
        let rest = left - List.fold_left (fun sum (_, share) -> sum + share) 0 floors in
        let shares = List.mapi (fun index (pane, share) -> (pane, if index < rest then share + 1 else share)) floors in
        let moved =
          List.map
            (fun (key, size) ->
              Option.fold ~none:(key, size)
                ~some:(fun (pane, share) ->
                  let step = min share (room pane size way) in
                  (key, match way with Grow -> size + step | Shrink -> size - step))
                (List.find_opt (fun ((pane : pane), _) -> pane.key = key) shares))
            sizes
        in
        let given = abs (total moved - total sizes) in
        if given = 0 then sizes else round moved (left - given)
    in
    round sizes (abs amount)
  in
  let shown = visible panes in
  let clamp pane size = Option.fold ~none:(max (floor_of pane) size) ~some:(fun top -> min top (max (floor_of pane) size)) (top_of pane) in
  let first =
    List.map
      (fun pane ->
        ( pane.key,
          clamp pane
            (Option.value (List.assoc_opt pane.key kept) ~default:(match pane.extent with Pixels pixels -> pixels | Share _ -> floor_of pane)) ))
      shown
  in
  let docked pane = match pane.extent with Pixels _ -> size_of first pane | Share _ -> 0 in
  let eased =
    match List.find_opt (fun pane -> match pane.extent with Share _ -> true | Pixels _ -> false) shown with
    | None -> first
    | Some _ ->
        let docks = List.fold_left (fun sum pane -> sum + docked pane) 0 shown in
        let widest = List.fold_left (fun most pane -> max most (docked pane)) 0 shown in
        let over = if docks + widest = 0 then 0 else docks - (length * docks / (docks + widest)) in
        if over <= 0 then first
        else spread shown ~weight:(fun pane -> Option.fold ~none:(docked pane) ~some:(fun _ -> 0) (List.assoc_opt pane.key kept)) first (-over)
  in
  let shared = spread shown ~weight:(fun pane -> match pane.extent with Share weight -> max 1 weight | Pixels _ -> 0) eased (length - total eased) in
  let settled = spread (List.rev shown) ~weight:(fun _ -> 1) shared (length - total shared) in
  List.map (fun pane -> (pane.key, Option.value ~default:0 (List.assoc_opt pane.key settled))) panes

let drag panes sizes ~handle ~by =
  let shown = visible panes in
  let before = List.rev (List.filteri (fun index _ -> index <= handle) shown)
  and after = List.filteri (fun index _ -> index > handle) shown in
  let capacity side way =
    List.fold_left
      (fun sum pane ->
        let more = room pane (size_of sizes pane) way in
        if sum = max_int || more = max_int then max_int else sum + more)
      0 side
  in
  let grows, shrinks = if by >= 0 then (before, after) else (after, before) in
  let amount = min (abs by) (min (capacity grows Grow) (capacity shrinks Shrink)) in
  let pushed side way =
    fst
      (List.fold_left
         (fun (changed, left) pane ->
           let size = size_of sizes pane in
           let step = min left (room pane size way) in
           ((pane.key, match way with Grow -> size + step | Shrink -> size - step) :: changed, left - step))
         ([], amount) side)
  in
  let changed = pushed grows Grow @ pushed shrinks Shrink in
  List.map (fun (key, size) -> (key, Option.value ~default:size (List.assoc_opt key changed))) sizes
