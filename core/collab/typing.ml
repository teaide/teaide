type t = (Person.t * string * float) list

let window = 4.
let empty = []

let heard t (person : Person.t) ~at typing =
  let others = List.filter (fun ((someone : Person.t), _, _) -> someone.id <> person.id) t in
  Option.fold ~none:others ~some:(fun item -> others @ [ (person, item, at) ]) typing

let current t ~at = List.filter_map (fun (person, item, since) -> if at < since +. window then Some (person, item) else None) t

let lapses t ~at =
  List.fold_left
    (fun soonest (_, _, since) ->
      let ends = since +. window in
      if ends <= at then soonest else Some (Option.fold ~none:ends ~some:(Float.min ends) soonest))
    None t
