(** The size the shared page is laid out at, in CSS pixels: that of the window of the person who last opened the browser
    or resized it, within what a page can be read at. *)

type t = private { width : int; height : int }

val default : t
val of_window : width:int -> height:int -> t
