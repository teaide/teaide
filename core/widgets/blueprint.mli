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

(** The names a new widget may not take: those the core reserves, and those of widgets some folder already holds. *)
type names = { reserved : string list; present : string list }

(** Writes the widget into [layer]; [project] is only read, for the files a template lists. *)
val written :
  Integration.Hub.t ->
  project:string ->
  layer:Layer.t ->
  names:names ->
  order ->
  (Protocol.widget_id, [> `Blueprint of rejection | `Hub of Integration.Hub.missing ]) result Lwt.t

val replied : (Protocol.widget_id, [< `Blueprint of rejection | `Hub of Integration.Hub.missing ]) result -> Protocol.reply
