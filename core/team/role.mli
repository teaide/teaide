(** What a person may do in the organization, from the least to the most: a guest reads and comments, a member also
    asks the mentor and requests access, a builder also starts goals, steers agents and proposes layers, an approver
    also rules on the queue, answers consent cards and invites. *)

type t = Guest | Member | Builder | Approver
type error = Unknown of string

val all : t list
val of_string : string -> (t, [> `Role of error ]) result
val to_string : t -> string
val rank : t -> int
val to_protocol : t -> Protocol.team_role
val of_protocol : Protocol.team_role -> t
