module Cards = Map.Make (String)

type t = { id : Chat.Ulid.t; title : string; columns : string list; cards : (Chat.Ulid.t * string) list; origin : Event.origin option }

let of_events events =
  match List.sort Event.compare events with
  | [] -> None
  | first :: _ as ordered ->
      Option.bind
        (List.find_map (fun (event : Event.t) -> match event.change with Created kind -> Some kind | _ -> None) ordered)
        (function
          | Issue -> None
          | Board ->
              let title, columns, cards, origin =
                List.fold_left
                  (fun (title, columns, cards, origin) (event : Event.t) ->
                    match event.change with
                    | Set (Title title) -> (title, columns, cards, origin)
                    | Set (Columns columns) -> (title, columns, cards, origin)
                    | Set (Card { issue; column }) -> (title, columns, Cards.add (Chat.Ulid.to_string issue) (issue, column) cards, origin)
                    | Imported found -> (title, columns, cards, Some (Option.value origin ~default:found))
                    | Created _ | Set (Body _ | Status _ | Assignee _ | Labels _) | Linked _ | Commented _ -> (title, columns, cards, origin))
                  ("", [], Cards.empty, None) ordered
              in
              Some
                {
                  id = first.subject;
                  title;
                  columns;
                  cards = List.filter_map (fun (_, (issue, column)) -> Option.map (fun column -> (issue, column)) column) (Cards.bindings cards);
                  origin;
                })
