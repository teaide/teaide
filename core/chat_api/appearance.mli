(** Where a widget with access to chats shows itself (board K, level 2), and how the kernel bounds what its view asks
    for by what the person granted. *)

(** A place app.json may ask for: a card in the thread, a banner over the composer, or the whole screen for at most
    so many seconds, always with Skip. *)
type place = Inline | Banner | Cover of Seconds.t

(** Where a widget's view asks to appear, as it drew it, before the grant bounds it. *)
type asked = Asked_inline | Asked_banner | Asked_cover of int

(** What the root of a drawn view asks for: [Chat.appear] is the root of the view, or the widget does not appear. *)
val asked : Yojson.Safe.t -> asked option

(** Where the widget appears: nothing when the grant lacks that place, and a cover never longer than the grant. *)
val granted : place list -> asked -> Protocol.chat_place option
