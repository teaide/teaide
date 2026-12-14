type t = Protocol.browser_input list

let still = []

let add (input : Protocol.browser_input) (hand : t) : t =
  match ((List.rev hand : t), input) with
  | Input_wheel last :: earlier, Input_wheel { x; y; dx; dy } -> List.rev (Protocol.Input_wheel { x; y; dx = last.dx +. dx; dy = last.dy +. dy } :: earlier)
  | Input_move _ :: earlier, Input_move _ -> List.rev (input :: earlier)
  | _, _ -> hand @ [ input ]

let next = function [] -> None | first :: rest -> Some (first, rest)
