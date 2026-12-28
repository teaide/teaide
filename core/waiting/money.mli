(** Amounts of money as Stripe counts them: whole numbers of a currency's smallest unit. *)

(** An amount as a person reads it, such as "$12.50" or "JPY 1250", from its currency's code. *)
val said : currency:string -> int -> string
