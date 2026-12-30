type asker = Asking | Gone

type t = {
  owing : Node.Owing.t;
  hearing : Node.Hearing.t;
  asked : int;
  answered : int;
  asker : asker;
  closed : int;  (** How often the connection was closed. *)
  mute : int;  (** Looks missed in a row while something was awaited. *)
  given_up : int;  (** The misses it was given up after; none when 0. *)
}

let init = { owing = Node.Owing.fresh; hearing = Node.Hearing.fresh; asked = 0; answered = 0; asker = Asking; closed = 0; mute = 0; given_up = 0 }

let owed s event =
  let owing, verdict = Node.Owing.step s.owing event in
  { s with owing; closed = (match verdict with Node.Owing.Close -> s.closed + 1 | Keep -> s.closed) }
[@@tla.ignore]

let heard s look mute =
  let hearing, verdict = Node.Hearing.step s.hearing look in
  { s with hearing; mute; given_up = (match verdict with Node.Hearing.Give_up -> mute | Wait | Look_again -> s.given_up) }
[@@tla.ignore]

let ask s = match s.asker with Asking when s.asked < 3 -> owed { s with asked = s.asked + 1 } Node.Owing.Asked | Asking | Gone -> s
let hang_up s = match s.asker with Asking -> owed { s with asker = Gone } Node.Owing.Hung_up | Gone -> s
let answer s = if s.answered < s.asked then owed { s with answered = s.answered + 1 } Node.Owing.Answered else s

let look_there s = if s.given_up = 0 then heard s (if s.answered < s.asked then Node.Hearing.There else Node.Hearing.Nothing_awaited) 0 else s
let look_mute s = if s.given_up = 0 && s.answered < s.asked then heard s Node.Hearing.Mute (s.mute + 1) else s

let[@tla.invariant] closed_once s = s.closed <= 1
let[@tla.invariant] closed_owes_nothing s = s.closed = 0 || (s.asker = Gone && s.answered = s.asked)
let[@tla.invariant] settled_is_closed s = not (s.asker = Gone && s.answered = s.asked) || s.closed = 1
let[@tla.invariant] given_up_after_two s = s.given_up = 0 || s.given_up = 2
let[@tla.invariant] two_misses_give_up s = s.mute < 2 || s.given_up = 2
