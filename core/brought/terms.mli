(** What the owner of a brought agent allows it, on her own device (board L, "Your rules for your agent"). *)

type sight = This_chat | Every_chat_you_see
type requests = Ask_me | Requests_allowed | Not_taken
type skills = Used_not_shown | Shared_in_room | Skills_off

(** How much of the chat before it joined its first turn reads. *)
type joining = Summary | Whole_chat | From_now

type t = { sight : sight; requests : requests; skills : skills; spend : Tokens.t;  (** Tokens a day on her account. *) joining : joining }

val of_protocol : Protocol.brought_terms -> t option
val to_protocol : t -> Protocol.brought_terms
