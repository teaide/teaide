(** The shared review queue: people with the approver role rule on what waits (an agent's or a person's diff, a
    layer proposal, an access request, a pull request), each ruling journaled with who gave it ([review.ruled]); the
    item's standing under the policy is journaled when it changes ([review.stood]); once it is approved, or someone
    asks for changes, the ruling is carried out ([carry]). A pull request's ruling is written to GitHub before it is
    recorded here, so [carry] does nothing more for one. *)

type t

(** What carrying out a settled item does. *)
type carry = {
  accept : Review.Item.t -> (unit, Protocol.problem) result Lwt.t;
  ask_changes : Review.Item.t -> note:string -> (unit, Protocol.problem) result Lwt.t;
}

val create : Log.t -> session:Protocol.session_id -> carry -> t

val review : Log.t -> Review.t

val stamp_of_string : string -> Chat.Stamp.t option
val stamp_to_string : Chat.Stamp.t -> string

val rule :
  t ->
  Permit.t ->
  need:Policy.need ->
  stands_for:(Handle.t -> string list -> string list) ->
  Review.Item.t ->
  Review.verdict ->
  (Policy.standing, Protocol.problem) result Lwt.t
