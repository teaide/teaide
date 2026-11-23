module Ids = Map.Make (String)

type t = { events : Event.t Ids.t; subjects : Event.t list Ids.t; clock : Chat.Stamp.t }

let empty = { events = Ids.empty; subjects = Ids.empty; clock = Chat.Stamp.zero }

let add (event : Event.t) t =
  let id = Chat.Ulid.to_string event.id in
  if Ids.mem id t.events then t
  else
    {
      events = Ids.add id event t.events;
      subjects = Ids.update (Chat.Ulid.to_string event.subject) (fun known -> Some (event :: Option.value ~default:[] known)) t.subjects;
      clock = Chat.Stamp.later t.clock event.stamp;
    }

let union one other = Ids.fold (fun _ event merged -> add event merged) other.events one

let unknown t events =
  List.rev
    (snd
       (List.fold_left
          (fun (seen, kept) (event : Event.t) ->
            let id = Chat.Ulid.to_string event.id in
            if Ids.mem id t.events || Ids.mem id seen then (seen, kept) else (Ids.add id () seen, event :: kept))
          (Ids.empty, []) events))

let events t = List.sort Event.compare (List.map snd (Ids.bindings t.events))
let of_subject t id = List.sort Event.compare (Option.value ~default:[] (Ids.find_opt (Chat.Ulid.to_string id) t.subjects))
let issues t = List.filter_map (fun (_, events) -> Issue.of_events events) (Ids.bindings t.subjects)
let boards t = List.filter_map (fun (_, events) -> Board.of_events events) (Ids.bindings t.subjects)
let clock t = t.clock
let size t = Ids.cardinal t.events
