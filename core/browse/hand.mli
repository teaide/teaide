(** What a person's hand did on the page and Chrome has not heard yet, oldest first: a trackpad scrolls many times a
    second, so a scroll or a move joins the one before it instead of waiting behind it. *)

type t

val still : t
val add : Protocol.browser_input -> t -> t
val next : t -> (Protocol.browser_input * t) option
