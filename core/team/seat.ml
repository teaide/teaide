type t = Full | Member | Guest
type error = Unknown of string

let all = [ Full; Member; Guest ]
let to_string = function Full -> "full" | Member -> "member" | Guest -> "guest"

let of_string text =
  Option.to_result ~none:(`Seat (Unknown text)) (List.find_opt (fun seat -> to_string seat = String.lowercase_ascii (String.trim text)) all)

let ceiling : t -> Role.t = function Full -> Approver | Member -> Member | Guest -> Guest
let for_role : Role.t -> t = function Approver | Builder -> Full | Member -> Member | Guest -> Guest
let to_protocol : t -> Protocol.seat = function Full -> Seat_full | Member -> Seat_member | Guest -> Seat_guest
