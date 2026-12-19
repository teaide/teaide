type t =
  | Purple [@name "purple"]
  | Teal [@name "teal"]
  | Cyan [@name "cyan"]
  | Magenta [@name "magenta"]
  | Green [@name "green"]
  | Blue [@name "blue"]
  | Red [@name "red"]
  | Gray [@name "gray"]
[@@deriving json] [@@compact_variants]

let palette = [| Purple; Teal; Cyan; Magenta; Green; Blue; Red; Gray |]
let nth index = palette.(abs index mod Array.length palette)

let to_string value = Derived.Word.said to_json value

let of_string name = Derived.Word.read of_json name

let hex = function
  | Purple -> "#be95ff"
  | Teal -> "#08bdba"
  | Cyan -> "#33b1ff"
  | Magenta -> "#ff7eb6"
  | Green -> "#42be65"
  | Blue -> "#78a9ff"
  | Red -> "#ff8389"
  | Gray -> "#a8a8a8"
