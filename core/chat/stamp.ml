type t = { time : int; count : int }

let zero = { time = 0; count = 0 }
let make ~time ~count = if time >= 0 && count >= 0 then Some { time; count } else None
let next t ~now = if now > t.time then { time = now; count = 0 } else { t with count = t.count + 1 }
let compare one other = match Int.compare one.time other.time with 0 -> Int.compare one.count other.count | order -> order
let later one other = if compare one other >= 0 then one else other
