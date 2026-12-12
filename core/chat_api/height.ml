type t = int

let most = 240
let of_int height = if height >= 1 && height <= most then Some height else None
let to_int height = height
