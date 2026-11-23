(** A billing class (docs/business.md): Full seats hold builders and approvers, Member seats members, Guest seats
    guests. A seat bounds the roles it can hold. *)

type t = Full | Member | Guest
type error = Unknown of string

val all : t list
val of_string : string -> (t, [> `Seat of error ]) result
val to_string : t -> string

(** The highest role the seat holds. *)
val ceiling : t -> Role.t

(** The cheapest seat that holds the role. *)
val for_role : Role.t -> t

val to_protocol : t -> Protocol.seat
