type t = Unseen | Seen of { spent : float; last : float }

let lease = 20.
let unseen = Unseen
let credit last ~at = Float.min lease (Float.max 0. (at -. last))
let spent t ~at = match t with Unseen -> 0. | Seen { spent; last } -> spent +. credit last ~at
let beat t ~at = match t with Seen { last; _ } when at < last -> t | Unseen | Seen _ -> Seen { spent = spent t ~at; last = at }

type countdown = Counting of { until : float } | Paused of { left : float } | Over

let countdown t ~from ~seconds ~at =
  let left = seconds -. (spent t ~at -. from) in
  match t with
  | _ when left <= 0. -> Over
  | Seen { last; _ } when at -. last < lease -> Counting { until = at +. left }
  | Unseen | Seen _ -> Paused { left }

let countdown_to_json = function
  | Counting { until } -> `Assoc [ ("state", `String "counting"); ("until", `Int (100 * Float.to_int (Float.round (until *. 10.)))) ]
  | Paused { left } -> `Assoc [ ("state", `String "paused"); ("left", `Int (Float.to_int (Float.ceil left))) ]
  | Over -> `Assoc [ ("state", `String "over") ]
