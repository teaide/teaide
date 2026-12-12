type budget = { rate : float; burst : float }
type t = { tokens : float; at : float }
type outcome = Taken of t | Short of { retry_after : float }

let full budget ~now = { tokens = budget.burst; at = now }

let take budget t ~now ~cost =
  let tokens = Float.min budget.burst (t.tokens +. (Float.max 0. (now -. t.at) *. budget.rate)) in
  match tokens >= cost with
  | true -> Taken { tokens = tokens -. cost; at = now }
  | false -> Short { retry_after = (cost -. tokens) /. budget.rate }
