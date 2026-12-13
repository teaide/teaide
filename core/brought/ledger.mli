(** What each payer's brought agents spent, a day at a time, against a cap. *)

type t

(** Whether a payer has some of today's cap left, or spent it all. *)
type standing = Within of { left : int } | Spent_out

val empty : t

(** [day] counts days since the epoch. *)
val charged : t -> payer:string -> day:int -> tokens:int -> cap:Tokens.t -> t * standing

val spent : t -> payer:string -> day:int -> int
