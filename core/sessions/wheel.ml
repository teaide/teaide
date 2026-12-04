type standing = Waiting | Let_in of Protocol.let_in_by | Reached of Protocol.agent_id

type interjection = {
  id : Protocol.interjection_id;
  by : Protocol.steerer;
  text : string;
  source : Protocol.interjection_source;
  agent : Protocol.agent_id option;
  at : float;
  standing : standing;
}

type t = {
  goal : Protocol.goal_id;
  holder : Protocol.steerer option;
  said : interjection list;  (** In the order said. *)
  entered : Protocol.interjection_id list;  (** In the order let in, newest first. *)
}

type refusal = Not_at_wheel of Protocol.steerer option | Unknown of Protocol.interjection_id | Settled of Protocol.interjection_id

let of_events goal events =
  let settled t id standing = { t with said = List.map (fun (i : interjection) -> if i.id = id then { i with standing } else i) t.said } in
  let mine t id = List.exists (fun (i : interjection) -> i.id = id) t.said in
  List.fold_left
    (fun t (event : Protocol.event) ->
      match event.body with
      | Goal_asked { goal = asked; by; name } when asked = goal -> { t with holder = Some { person = by; name } }
      | Wheel_taken { goal = taken; by } when taken = goal -> { t with holder = Some by }
      | Wheel_handed { goal = handed; holder; _ } when handed = goal -> { t with holder = Some holder }
      | Wheel_interjected { goal = said; interjection; agent; by; text; source } when said = goal ->
          { t with said = t.said @ [ { id = interjection; by; text; source; agent; at = event.ts; standing = Waiting } ] }
      | Wheel_let_in { interjection; by } when mine t interjection -> { (settled t interjection (Let_in by)) with entered = interjection :: t.entered }
      | Wheel_reached { interjection; agent } when mine t interjection -> settled t interjection (Reached agent)
      | _ -> t)
    { goal; holder = None; said = []; entered = [] }
    events

let holder t = t.holder
let said t = t.said
let waiting t = List.filter (fun (i : interjection) -> i.standing = Waiting) t.said
let admitted t = List.filter_map (fun id -> List.find_opt (fun (i : interjection) -> i.id = id) t.said) (List.rev t.entered)
let taken t by = Protocol.Wheel_taken { goal = t.goal; by }

(** Where a person stands to the wheel. *)
type seat = Holds | Free | Watches

let seat t (by : Protocol.steerer) =
  Option.fold ~none:Free ~some:(fun (holder : Protocol.steerer) -> match String.equal holder.person by.person with true -> Holds | false -> Watches) t.holder

let handed t ~by holder =
  match seat t by with Holds -> Ok (Protocol.Wheel_handed { goal = t.goal; by; holder }) | Free | Watches -> Error (Not_at_wheel t.holder)

let interjected t interjection ~by ~agent source text =
  let said = Protocol.Wheel_interjected { goal = t.goal; interjection; agent; by; text; source } in
  match seat t by with Holds | Free -> [ said; Wheel_let_in { interjection; by = By_policy } ] | Watches -> [ said ]

let let_in t ~by id =
  match (List.find_opt (fun (i : interjection) -> i.id = id) t.said, seat t by) with
  | None, _ -> Error (Unknown id)
  | Some _, (Free | Watches) -> Error (Not_at_wheel t.holder)
  | Some { standing = Let_in _ | Reached _; _ }, Holds -> Error (Settled id)
  | Some { standing = Waiting; _ }, Holds -> Ok (Protocol.Wheel_let_in { interjection = id; by = By_wheel { holder = by } })
