type t = { width : int; height : int }

let default = { width = 960; height = 600 }

let of_window ~width ~height =
  let within least most size = max least (min most size) in
  { width = within 320 2560 width; height = within 240 1600 height }
