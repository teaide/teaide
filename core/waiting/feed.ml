type t = Protocol.waiting_item list
type later = { key : string; until : string }

let ordered items =
  let newest =
    List.fold_left
      (fun kept (item : Protocol.waiting_item) ->
        match List.find_opt (fun (known : Protocol.waiting_item) -> known.key = item.key) kept with
        | Some known when String.compare known.at item.at >= 0 -> kept
        | Some _ | None -> item :: List.filter (fun (known : Protocol.waiting_item) -> known.key <> item.key) kept)
      [] items
  in
  List.sort
    (fun (a : Protocol.waiting_item) (b : Protocol.waiting_item) -> match String.compare b.at a.at with 0 -> String.compare a.key b.key | order -> order)
    newest

let gathered ~kept read =
  ordered
    (List.concat_map
       (fun (source, answer) ->
         let own = List.filter (fun (item : Protocol.waiting_item) -> item.source = source) in
         Option.fold ~none:(own kept) ~some:own answer)
       read
    @ List.filter (fun (item : Protocol.waiting_item) -> not (List.mem_assoc item.source read)) kept)

let shown ~following ~muted ~later ~now feed =
  List.filter
    (fun (item : Protocol.waiting_item) ->
      List.mem item.source following
      && (not (List.mem item.kind muted))
      && not (List.exists (fun put -> put.key = item.key && String.compare put.until now > 0) later))
    feed

let arrived ~before ~answered after =
  List.filter
    (fun (item : Protocol.waiting_item) ->
      List.mem item.source answered && not (List.exists (fun (known : Protocol.waiting_item) -> known.key = item.key) before))
    after

let counts feed =
  List.fold_left
    (fun counted (item : Protocol.waiting_item) ->
      match List.assoc_opt item.source counted with
      | Some count -> List.map (fun (source, n) -> if source = item.source then (source, count + 1) else (source, n)) counted
      | None -> counted @ [ (item.source, 1) ])
    [] feed
