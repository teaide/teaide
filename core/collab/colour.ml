type t = Purple | Teal | Cyan | Magenta | Green | Blue | Red | Gray

let palette = [| Purple; Teal; Cyan; Magenta; Green; Blue; Red; Gray |]
let nth index = palette.(abs index mod Array.length palette)

let to_string = function
  | Purple -> "purple"
  | Teal -> "teal"
  | Cyan -> "cyan"
  | Magenta -> "magenta"
  | Green -> "green"
  | Blue -> "blue"
  | Red -> "red"
  | Gray -> "gray"

let of_string name = Array.find_opt (fun colour -> to_string colour = name) palette

let hex = function
  | Purple -> "#be95ff"
  | Teal -> "#08bdba"
  | Cyan -> "#33b1ff"
  | Magenta -> "#ff7eb6"
  | Green -> "#42be65"
  | Blue -> "#78a9ff"
  | Red -> "#ff8389"
  | Gray -> "#a8a8a8"
