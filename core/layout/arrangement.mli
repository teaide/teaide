(** A person's arrangement of a workspace pack: the data the shell keeps over the program's defaults, folded from the
    [layout.committed] events of one viewer. Per named layout: each split's pane sizes, which panes and docks show,
    which item each stack or rail shows, and the files marked as viewed in each review; across layouts: the open
    documents and their groups. A key the program no longer has stays, dormant, and applies again if it comes back. *)

type t

(** Why an arrangement did not read back. *)
type error = Malformed of string

val empty : t
val apply : layout:string -> Protocol.layout_change -> t -> t
val fold : viewer:string -> Protocol.event list -> t
val json : t -> Yojson.Safe.t
val of_json : Yojson.Safe.t -> (t, [> `Arrangement of error ]) result
val equal : t -> t -> bool

val host : Log.t -> session:Protocol.session_id -> Integration.Hub.t -> (unit, [> `Hub of Integration.Hub.problem ]) result
