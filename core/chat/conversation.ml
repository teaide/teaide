type turn = { id : Ulid.t; stamp : Stamp.t; author : Author.t; turn : Event.turn; quoted : Ulid.t option }
type fate = Live | Deleted | Hidden
type fork = { source : Ulid.t; through : Ulid.t }
type origin = { project : Ulid.t; place : Event.place }

type t = {
  id : Ulid.t;
  title : string;
  starter : Author.t;
  started : Stamp.t;
  updated : Stamp.t;
  turns : turn list;
  authors : Author.t list;
  pin : Event.pin;
  shelf : Event.shelf;
  visibility : Event.visibility;
  fate : fate;
  fork : fork option;
  origin : origin option;
  linked : Event.place list;
  native : Native_session.next;
  answered_in : (Ulid.t * Native_session.place) list;
}

let of_events first rest =
  let events = List.sort Event.compare (first :: rest) in
  let earliest = List.hd events and newest = List.nth events (List.length events - 1) in
  let latest pick default =
    let newer (one : Event.t) (other : Event.t) =
      match Stamp.compare one.stamp other.stamp with
      | 0 -> ( match String.compare (Author.key one.author) (Author.key other.author) with 0 -> Ulid.compare one.id other.id | order -> order)
      | order -> order
    in
    Option.fold ~none:default ~some:snd
      (List.fold_left
         (fun held (event : Event.t) ->
           Option.fold ~none:held
             ~some:(fun value ->
               match held with Some (holder, _) when newer holder event >= 0 -> held | Some _ | None -> Some (event, value))
             (pick event.change))
         None events)
  in
  let turns =
    List.filter_map
      (fun (event : Event.t) ->
        match event.change with
        | Turn { turn; quoted } -> Some { id = event.id; stamp = event.stamp; author = event.author; turn; quoted }
        | Forked _ | Titled _ | Pin _ | Shelf _ | Visibility _ | Deleted | Hidden | Placed _ | Linked _ | Bound _ -> None)
      events
  in
  let starter =
    Option.value ~default:earliest.author
      (List.find_map
         (fun (event : Event.t) ->
           match event.change with
           | Turn { turn = Said _; _ } | Forked _ -> Some event.author
           | Turn { turn = Answered _ | Unanswered _ | Moved _ | Acted _; _ } | Titled _ | Pin _ | Shelf _ | Visibility _ | Deleted | Hidden | Placed _ | Linked _ | Bound _ -> None)
         events)
  in
  let said =
    List.find_map (fun turn -> match turn.turn with Said { text; _ } -> Some text | Answered _ | Unanswered _ | Moved _ | Acted _ -> None) turns
  in
  let headline text =
    let line = List.hd (String.split_on_char '\n' (String.trim text)) in
    String.trim (fst (Assist.Clip.cut ~room:80 line))
  in
  let tombstoned =
    List.exists
      (fun (event : Event.t) -> match event.change with Deleted -> Author.key event.author = Author.key starter | _ -> false)
      events
  in
  {
    id = earliest.conversation;
    title = latest (function Titled title -> Some title | _ -> None) (Option.fold ~none:"Untitled" ~some:headline said);
    starter;
    started = earliest.stamp;
    updated = newest.stamp;
    turns;
    authors =
      List.fold_left
        (fun known turn -> if List.exists (fun author -> Author.key author = Author.key turn.author) known then known else known @ [ turn.author ])
        [] turns;
    pin = latest (function Pin pin -> Some pin | _ -> None) Event.Unpinned;
    shelf = latest (function Shelf shelf -> Some shelf | _ -> None) Event.Active;
    visibility = latest (function Visibility visibility -> Some visibility | _ -> None) Event.Private;
    fate =
      (match (tombstoned, List.exists (fun (event : Event.t) -> event.change = Hidden) events) with
      | true, _ -> Deleted
      | false, true -> Hidden
      | false, false -> Live);
    fork = List.find_map (fun (event : Event.t) -> match event.change with Forked { source; through } -> Some { source; through } | _ -> None) events;
    origin = List.find_map (fun (event : Event.t) -> match event.change with Placed { project; place } -> Some { project; place } | _ -> None) events;
    linked =
      List.fold_left
        (fun known (event : Event.t) -> match event.change with Linked place when not (List.mem place known) -> known @ [ place ] | _ -> known)
        [] events;
    native =
      List.fold_left
        (fun next (event : Event.t) ->
          match event.change with
          | Bound (Answered_in { place; _ }) -> Native_session.Continuing place
          | Bound (Fork_of place) -> Branching place
          | Turn { turn = Moved _; _ } -> (
              match next with
              | Native_session.Continuing ({ runtime = Codex; _ } as place) -> Native_session.Branching place
              | _ -> next)
          | Turn _ | Forked _ | Titled _ | Pin _ | Shelf _ | Visibility _ | Deleted | Hidden | Placed _ | Linked _ -> next)
        Native_session.Opening events;
    answered_in = List.filter_map (fun (event : Event.t) -> match event.change with Bound (Answered_in { place; reply }) -> Some (reply, place) | _ -> None) events;
  }
