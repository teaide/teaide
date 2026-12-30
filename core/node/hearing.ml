type t = Heard | Missed
type look = Nothing_awaited | There | Mute
type verdict = Wait | Look_again | Give_up

let fresh = Heard

let step t look =
  match (t, look) with
  | (Heard | Missed), (Nothing_awaited | There) -> (Heard, Wait)
  | Heard, Mute -> (Missed, Look_again)
  | Missed, Mute -> (Heard, Give_up)
