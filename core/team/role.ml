type t = Guest | Member | Builder | Approver
type error = Unknown of string

let all = [ Guest; Member; Builder; Approver ]
let to_string = function Guest -> "guest" | Member -> "member" | Builder -> "builder" | Approver -> "approver"

let of_string text =
  Option.to_result ~none:(`Role (Unknown text)) (List.find_opt (fun role -> to_string role = String.lowercase_ascii (String.trim text)) all)

let rank = function Guest -> 0 | Member -> 1 | Builder -> 2 | Approver -> 3

let to_protocol : t -> Protocol.team_role = function
  | Guest -> Role_guest
  | Member -> Role_member
  | Builder -> Role_builder
  | Approver -> Role_approver

let of_protocol : Protocol.team_role -> t = function
  | Role_guest -> Guest
  | Role_member -> Member
  | Role_builder -> Builder
  | Role_approver -> Approver
