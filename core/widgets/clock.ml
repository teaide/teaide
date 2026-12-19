let fastest = 33
let interval asked = max fastest asked

type flight = Free | Taking
type t = { last : float option; flight : flight }

let idle = { last = None; flight = Free }

type held = Too_soon | Unseen | Busy
type tick = Let_in of t | Held of held

let ticked clock ~(sight : Protocol.visibility) ~at =
  match (sight, clock.flight, clock.last) with
  | Hidden, _, _ -> Held Unseen
  | Shown, Taking, _ -> Held Busy
  | Shown, Free, Some last when Duration.compare (Duration.between last at) (Duration.of_ms fastest) < 0 -> Held Too_soon
  | Shown, Free, (Some _ | None) -> Let_in { last = Some at; flight = Taking }

let taken clock = { clock with flight = Free }
