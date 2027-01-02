type t = {
  approvals : string Node.Approvals.t;
  waiting : string list;  (** Calls that wait for an answer. *)
  shown : string list;  (** Askers whose own question the person sees. *)
  ended : string list;
}

let init = { approvals = Node.Approvals.fresh; waiting = []; shown = []; ended = [] }

let without gone askers = List.filter (fun asker -> not (List.mem asker gone)) askers [@@tla.ignore]

let stepped s event =
  let approvals, verdict = Node.Approvals.step s.approvals event in
  let s = { s with approvals } in
  match verdict with
  | Node.Approvals.Let_in askers -> { s with waiting = without askers s.waiting; shown = without askers s.shown }
  | Turn_away asker -> { s with waiting = without [ asker ] s.waiting; shown = without [ asker ] s.shown }
  | Ask | Join | Nothing -> s
[@@tla.ignore]

let want s asker =
  if List.mem asker s.ended || List.mem asker s.waiting then s
  else
    let approvals, verdict = Node.Approvals.step s.approvals (Node.Approvals.Wants asker) in
    { s with approvals; waiting = asker :: s.waiting; shown = (match verdict with Node.Approvals.Ask -> asker :: s.shown | Join | Let_in _ | Turn_away _ | Nothing -> s.shown) }
[@@tla.domain ("asker", [ "a"; "b"; "c" ])]

let allow s asker = if List.mem asker s.shown then stepped s Node.Approvals.Allowed else s [@@tla.domain ("asker", [ "a"; "b"; "c" ])]
let decline s asker = if List.mem asker s.shown then stepped s (Node.Approvals.Declined asker) else s [@@tla.domain ("asker", [ "a"; "b"; "c" ])]

let leave s asker =
  if List.mem asker s.ended then s else stepped { s with ended = asker :: s.ended; shown = without [ asker ] s.shown } (Node.Approvals.Left asker)
[@@tla.domain ("asker", [ "a"; "b"; "c" ])]

let[@tla.invariant] who_waits_sees_a_question s = List.for_all (fun asker -> List.mem asker s.shown) s.waiting
let[@tla.invariant] no_question_without_a_wait s = List.for_all (fun asker -> List.mem asker s.waiting) s.shown
let[@tla.invariant] who_left_waits_for_nothing s = List.for_all (fun asker -> not (List.mem asker s.waiting)) s.ended
