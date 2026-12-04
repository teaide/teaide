(** A streamed reply put together from its events, as far as they came. *)

type t

(** Where the reply stands: still coming, answered, declined in a category, or failed with the provider's report. *)
type ending = Coming | Answered | Refused of string | Failed of { code : string; message : string }

val empty : t
val heard : t -> Event.t -> t

(** The thinking, every piece in order. *)
val thinking : t -> string

(** The reply: [claude -p]'s result once it came, else every piece of text in order. *)
val text : t -> string

(** The tokens the provider reported: [claude -p]'s result once it came, else the largest count of each kind the
    stream gave (the API's counts only grow). *)
val usage : t -> Llm.usage

(** Whether the provider reported any usage at all. *)
val counted : t -> [ `Reported | `Unreported ]

val ending : t -> ending
