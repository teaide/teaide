(** A chat's review of one pull request: the comments its agents and the person wrote on lines, and what was sent. *)

type t = {
  pull : Protocol.pulled;
  remarks : Protocol.review_remark list;  (** In the order they were first written. *)
  answer : Protocol.review_answer;  (** What the agent would answer; the person picks. *)
  words : string;  (** What the agent would say of the whole. *)
  standing : Protocol.sending;
}

(** The review the chat has open: the last pull request opened in it. *)
val of_events : Protocol.session_ref -> Protocol.event list -> t option

val unsent : t -> Protocol.review_remark list

(** A review GitHub takes, in one call: approval, or something said, and nothing it has already. *)
module Outgoing : sig
  type review := t
  type t

  val of_review : review -> answer:Protocol.review_answer -> words:string -> (t, [> `Nothing_said ]) result
  val pull : t -> Protocol.pulled
  val answer : t -> Protocol.review_answer
  val words : t -> string
  val remarks : t -> Protocol.review_remark list
end
