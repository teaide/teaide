open Jsonkit.Primitives

type asked = { cols : int option; [@option] rows : int option [@option] } [@@deriving to_json]
type t = { cols : int; rows : int }

let make ~cols ~rows = if cols >= 2 && cols <= 1000 && rows >= 1 && rows <= 1000 then Some { cols; rows } else None

let default = { cols = 120; rows = 30 }

let of_asked (asked : asked) =
  Option.to_result ~none:(`Size asked) (make ~cols:(Option.value ~default:default.cols asked.cols) ~rows:(Option.value ~default:default.rows asked.rows))
