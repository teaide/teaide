(** The project's widgets: each a long-lived program the core runs on teagent and draws. *)

type t

(** Widgets draw on [display]: a widget no compositor shows follows its sources but computes no view. *)
val create :
  Log.t -> hub:Integration.Hub.t -> project:string -> session:Protocol.session_id -> packs:string list -> display:Display.t -> t
val run : t -> unit Lwt.t
val make : t -> Blueprint.order -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t

val event :
  t ->
  widget:Protocol.widget_id ->
  path:Yojson.Safe.t ->
  text:string option ->
  reply:(Protocol.reply -> unit Lwt.t) ->
  unit Lwt.t

val watch : t -> sources:string list -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t

val view : t -> call:string -> value:Yojson.Safe.t -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t

(** The Code screen's active file changed: widgets following [Teaide.activeFileFeed] get it. *)
val focus : t -> path:string option -> unit Lwt.t
