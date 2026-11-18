(** Comment threads as the log has them: what each is on, and whether it is resolved. *)

type t

(** A comment's text: not blank, at most 16 KB, trimmed. *)
module Text : sig
  type t
  type refusal = Empty | Too_long

  val of_string : string -> (t, [> `Text of refusal ]) result
end

type refusal =
  | Unknown_thread  (** No comment with that id starts a thread. *)
  | Resolved_thread  (** The thread was already resolved. *)

val create : Log.t -> session:Protocol.session_id -> t
val start : t -> author:Protocol.person_id -> Protocol.target -> Text.t -> unit
val reply : t -> author:Protocol.person_id -> Protocol.comment_id -> Text.t -> (unit, [> `Thread of refusal ]) result
val resolve : t -> by:Protocol.person_id -> Protocol.comment_id -> (unit, [> `Thread of refusal ]) result
