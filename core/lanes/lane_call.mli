(** What a room agent does in its lane, as a call of the [lane] integration says it. Only the agent's own turn does it,
    inside its lane: the hosted tools answer anyone else with a refusal. *)

type path = { path : string }
type written = { path : string; content : string }
type edited = { path : string; old : string; fresh : string }
type command = { command : string }
type t = Read of path | Write of written | Edit of edited | Run of command

val offers : t Integration.Offer.t list
val hosted : Integration.Hub.served list
