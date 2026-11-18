type t = { cols : int; rows : int }

let make ~cols ~rows = if cols >= 2 && cols <= 1000 && rows >= 1 && rows <= 1000 then Some { cols; rows } else None

let default = { cols = 120; rows = 30 }

let of_arguments arguments =
  let open Yojson.Safe.Util in
  let given key fallback =
    match member key arguments with `Null -> Some fallback | `Int number -> Some number | _ -> None
  in
  Option.to_result
    ~none:(`Size (`Assoc [ ("cols", member "cols" arguments); ("rows", member "rows" arguments) ]))
    (Option.bind (given "cols" default.cols) (fun cols -> Option.bind (given "rows" default.rows) (fun rows -> make ~cols ~rows)))
