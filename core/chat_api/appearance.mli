(** Where a widget with access to chats shows itself, bounded by the grant. *)

(** Where app.json lets a widget show: the thread, over the composer, or the screen for so many seconds. *)
type place = Inline | Banner | Cover of Seconds.t

(** Where a widget's view asks to appear, before the grant bounds it. *)
type asked = Asked_inline | Asked_banner | Asked_cover of int | Waits_in_bar | Asks_from_bar

val asked : Yojson.Safe.t -> asked option

val granted : place list -> Bar.t -> asked -> Protocol.chat_place option
