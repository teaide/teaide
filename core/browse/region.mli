(** The elements a band drawn over a page takes: those wholly inside it, outermost only, so a card counts once and its
    title and button inside it do not count again. *)

(** An element of the page with its box in the page's CSS pixels. *)
type element = { path : Selector.path; box : Protocol.browser_box }

(** The elements wholly inside [band] that have no ancestor also wholly inside it, in document order. *)
val taken : band:Protocol.browser_box -> element list -> element list

(** The smallest box around all the elements, or [None] for none. *)
val bounds : element list -> Protocol.browser_box option
