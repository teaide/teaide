(** The [listen] tool: the events a person's page follows, read after a cursor (a log sequence number), filtered by
    kind and by conversation, waiting up to [wait] seconds for the first one. Every event kind of the protocol is
    listenable; what reaches the person is what their page gets. *)

type t = private { after : int; kinds : string list; conversation : string option; wait : float }

val name : string
val listed : Yojson.Safe.t

(** Why the arguments are no listen: the field and what it should be. *)
type refusal = Misshaped of { field : string; expected : string }

val of_arguments : Yojson.Safe.t -> (t, refusal) result
val explained : refusal -> string

(** The events of these ([event_to_json]) that the listen keeps. *)
val kept : t -> Yojson.Safe.t list -> Yojson.Safe.t list

(** The answer: the events and the cursor to listen after next. *)
val answer : cursor:int -> Yojson.Safe.t list -> Yojson.Safe.t

(** The most events one answer carries. *)
val most : int
