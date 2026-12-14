(** The protocol commands the widget library sends ([Elm.Kernel.Agent.call]), by the call its module makes:
    [people.invite] sends [person.invite]. The widget host runs exactly these for the person who pressed, and MCP
    lists exactly these as tools, named [tool] (the call with [__] for its dot; [chat__say] for [brought.ask], which
    says something in a chat), so the two never drift. *)

type t = private { call : string; kind : string; tool : string }

val all : t list
val of_call : string -> t option

(** The command a call's JSON makes, when it reads as one of the call's own kind. *)
val command : t -> Yojson.Safe.t -> Protocol.command option
