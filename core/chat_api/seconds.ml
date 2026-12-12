type t = int

let most = 60
let of_int seconds = if seconds >= 1 && seconds <= most then Some seconds else None
let to_int seconds = seconds
