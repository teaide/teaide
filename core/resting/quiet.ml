type t = int
type verdict = Keep | Rest

let fresh = 0
let looks = 20

let step t (standing : Standing.t) =
  match standing with
  | Watched | Working | Reachable -> (fresh, Keep)
  | Idle when t + 1 >= looks -> (fresh, Rest)
  | Idle -> (t + 1, Keep)
