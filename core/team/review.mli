(** The shared queue's rulings: who ruled what on which item. The fold keeps each person's latest ruling on each item
    (by its hybrid clock stamp, ties broken by the ruling itself), so cores and replays that see the same rulings in
    any order, any number of times, hold the same state. *)

(** What can be ruled on. A pull request is ruled on one revision: a new revision is a new item. *)
module Item : sig
  type t =
    | Diff of Protocol.diff_id
    | Layer of Protocol.proposal_id
    | Access of Protocol.access_id
    | Pull of { pull : Protocol.pull_id; revision : string }

  val compare : t -> t -> int
  val to_protocol : t -> Protocol.review_item
  val of_protocol : Protocol.review_item -> t
end

type verdict = Approve | Ask_changes of string

type ruling = { item : Item.t; by : Handle.t; name : string; role : Role.t; verdict : verdict; stamp : Chat.Stamp.t }
type t

val empty : t
val add : t -> ruling -> t
val of_list : ruling list -> t

(** Each person's latest ruling on the item, ordered by handle. *)
val rulings : t -> Item.t -> ruling list

val equal : t -> t -> bool
