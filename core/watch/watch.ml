module Patience = struct
  type t = float

  let default = 300.
  let of_minutes minutes = if Float.is_finite minutes && minutes > 0. then Some (minutes *. 60.) else None
  let seconds t = t
end

type signal = Began of Protocol.agent_wait | Heard | Asked_person | Gone

type transition =
  | Went_quiet of { agent : Protocol.agent_id; minutes : int; waiting : Protocol.agent_wait }
  | Came_back of Protocol.agent_id

(** Where an agent stands: busy since its last sign of life, waiting for the person, or reported quiet. *)
type standing =
  | Busy of { since : float; waiting : Protocol.agent_wait }
  | With_person
  | Quiet of { since : float; waiting : Protocol.agent_wait }

(** One watched agent. *)
type entry = { agent : Protocol.agent_id; patience : Patience.t; standing : standing }

type t = entry list

let empty = []

let watched t agent patience ~at =
  { agent; patience; standing = Busy { since = at; waiting = Own_work } } :: List.filter (fun (entry : entry) -> entry.agent <> agent) t

let signal t agent ~at signal =
  List.fold_right
    (fun (entry : entry) (kept, transitions) ->
      match (entry.agent = agent, signal) with
      | false, _ -> (entry :: kept, transitions)
      | true, Gone -> (kept, transitions)
      | true, (Began _ | Heard | Asked_person) ->
          let standing =
            match signal with
            | Began waiting -> Busy { since = at; waiting }
            | Heard | Gone -> Busy { since = at; waiting = Own_work }
            | Asked_person -> With_person
          in
          ( { entry with standing } :: kept,
            match entry.standing with Quiet _ -> Came_back agent :: transitions | Busy _ | With_person -> transitions ))
    t ([], [])

let tick t ~now =
  List.fold_right
    (fun (entry : entry) (kept, transitions) ->
      match entry.standing with
      | Busy { since; waiting } when now -. since >= Patience.seconds entry.patience ->
          ( { entry with standing = Quiet { since; waiting } } :: kept,
            Went_quiet { agent = entry.agent; minutes = int_of_float ((now -. since) /. 60.); waiting } :: transitions )
      | Busy _ | With_person | Quiet _ -> (entry :: kept, transitions))
    t ([], [])
