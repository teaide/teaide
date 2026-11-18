(** The project's append-only event log; [seq] is the 1-based position. *)

type t

type error =
  | Unreadable of string  (** The log file could not be opened or read. *)
  | Corrupt of { line : int; reason : string }  (** A complete line that does not decode. *)

val open_ : dir:string -> (t, [> `Log of error ]) result

val append : t -> session:Protocol.session_id -> Protocol.body -> Protocol.event
val last : t -> int
val since : t -> int -> Protocol.event list
val after : t -> int -> Protocol.event list Lwt.t
