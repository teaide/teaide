(** The [listen] tool: the events a person's page follows, read after a cursor (a log sequence number), filtered by
    kind and by conversation, waiting up to [wait] seconds for the first one. Every event kind of the protocol is
    listenable; what reaches the person is what their page gets. *)

type t = private { after : int; kinds : string list; conversation : string option; wait : float }

val name : string
val listed : Mcp_wire.Tool.t

(** Why the arguments are no listen: the field and what it should be. *)
type refusal = Misshaped of { field : string; expected : string }

val of_arguments : Yojson.Safe.t -> (t, refusal) result
val explained : refusal -> string

(** The answer of the events of these ([event_to_json]) that the listen keeps, at most [most], with the cursor after the
    last of them, or [cursor] when all were kept; none when it keeps none. *)
val kept : t -> cursor:int -> Yojson.Safe.t list -> Yojson.Safe.t option

(** The answer: the events and the cursor to listen after next. *)
val answer : cursor:int -> Yojson.Safe.t list -> Yojson.Safe.t

(** The most events one answer carries. *)
val most : int
