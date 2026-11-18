(** Widget files written from a template over one source, with no model involved. *)

(** What a person asked a widget to be made from. *)
type order

(** Why a widget was not written, with what was asked for. *)
type rejection =
  | Name_invalid of string
  | Name_reserved of string
  | Exists of Protocol.widget_id
  | No_source of string
  | Unwritable of Protocol.widget_id

val tool : name:string option -> integration:string -> tool:string -> Yojson.Safe.t -> order
val bus : name:string option -> source:string -> order
val asked : string -> order option

val written :
  Integration.Hub.t ->
  project:string ->
  taken:string list ->
  order ->
  (Protocol.widget_id, [> `Blueprint of rejection | `Hub of Integration.Hub.missing ]) result

val replied : (Protocol.widget_id, [< `Blueprint of rejection | `Hub of Integration.Hub.missing ]) result -> Protocol.reply
