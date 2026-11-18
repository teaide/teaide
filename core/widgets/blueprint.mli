(** Widget files written from a template over one source, with no model involved. *)

(** What a person asked a widget to be made from. *)
type order

val ordered : Protocol.command -> order option
val written :
  Integration.Hub.t -> project:string -> taken:string list -> order -> (Protocol.widget_id, [> `Blueprint of Protocol.widget_rejection ]) result
val replied : (Protocol.widget_id, [< `Blueprint of Protocol.widget_rejection ]) result -> Protocol.reply
