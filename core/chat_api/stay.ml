open Jsonkit.Primitives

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

type state = Active [@name "counting"] | Resting [@name "paused"] | Finished [@name "over"] [@@deriving to_json] [@@compact_variants]
type wire = { state : state; until : int option; [@option] [@drop_default] left : int option; [@option] [@drop_default] } [@@deriving to_json]

let countdown_to_json countdown =
  let wire =
    match countdown with
    | Counting { until } -> { state = Active; until = Some (100 * Float.to_int (Float.round (until *. 10.))); left = None }
    | Paused { left } -> { state = Resting; until = None; left = Some (Float.to_int (Float.ceil left)) }
    | Over -> { state = Finished; until = None; left = None }
  in
  (wire_to_json wire :> Yojson.Safe.t)
