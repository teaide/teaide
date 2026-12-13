type t = int

let of_int n = if n > 0 then Some n else None
let smaller (a : t) (b : t) = min a b
