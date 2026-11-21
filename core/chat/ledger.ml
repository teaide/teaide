module Ids = Map.Make (String)

type t = { events : Event.t Ids.t; threads : Event.t list Ids.t; clock : Stamp.t }

let empty = { events = Ids.empty; threads = Ids.empty; clock = Stamp.zero }

let add (event : Event.t) t =
  let id = Ulid.to_string event.id in
  if Ids.mem id t.events then t
  else
    {
      events = Ids.add id event t.events;
      threads =
        Ids.update (Ulid.to_string event.conversation) (fun known -> Some (event :: Option.value ~default:[] known)) t.threads;
      clock = Stamp.later t.clock event.stamp;
    }

let union one other = Ids.fold (fun _ event merged -> add event merged) other.events one

let unknown t events =
  List.rev
    (snd
       (List.fold_left
          (fun (seen, kept) (event : Event.t) ->
            let id = Ulid.to_string event.id in
            if Ids.mem id t.events || Ids.mem id seen then (seen, kept) else (Ids.add id () seen, event :: kept))
          (Ids.empty, []) events))

let events t = List.sort Event.compare (List.map snd (Ids.bindings t.events))
let of_conversation t id = List.sort Event.compare (Option.value ~default:[] (Ids.find_opt (Ulid.to_string id) t.threads))

let conversation t id =
  match of_conversation t id with first :: rest -> Some (Conversation.of_events first rest) | [] -> None

let conversations t =
  List.sort
    (fun (one : Conversation.t) (other : Conversation.t) ->
      match Stamp.compare other.updated one.updated with 0 -> Ulid.compare one.id other.id | order -> order)
    (List.filter_map
       (fun (_, events) -> match events with first :: rest -> Some (Conversation.of_events first rest) | [] -> None)
       (Ids.bindings t.threads))

let clock t = t.clock
let size t = Ids.cardinal t.events
