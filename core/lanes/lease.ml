type t = int

let first = 1
let next t = t + 1
let of_int n = if n > 0 then Some n else None
