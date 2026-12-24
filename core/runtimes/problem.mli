(** Why a runtime's turn gave no reply: words TeaIDE or the runtime said, or its process ended under the turn. *)

type ended = { status : Unix.process_status; said : string list  (** The last lines of its stderr. *) }
type t = Told of string | Ended of ended

(** One line for a log or a tool's answer. *)
val words : t -> string
