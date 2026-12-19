type budget = { rate : float; burst : float }
type t = { tokens : float; at : float }
type outcome = Taken of t | Short of { retry_after : Duration.t }

let every span ~burst = { rate = 1. /. Float.max (Duration.to_seconds span) Float.epsilon; burst = float_of_int (max 1 burst) }
let full budget ~now = { tokens = budget.burst; at = now }
let refilled budget t ~now = Float.min budget.burst (t.tokens +. (Float.max 0. (now -. t.at) *. budget.rate))

let take budget t ~now ~cost =
  let tokens = refilled budget t ~now in
  match tokens >= cost with
  | true -> Taken { tokens = tokens -. cost; at = Float.max now t.at }
  | false -> Short { retry_after = Duration.add (Duration.of_seconds ((cost -. tokens) /. budget.rate)) (Duration.of_ms 1) }

let drawn budget t ~now = match refilled budget t ~now < budget.burst with true -> Some t | false -> None
