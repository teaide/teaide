(** What a widget's or a layer's program may call (docs/os.md §6.2, OS-5): the calls of each device module its sources
    import, and every feed. Reviewed as the capabilities of a widget or a layer, it is enforced as teagent's ceiling
    (R-T141), so a call outside it is refused before any layer or consent card sees it. *)

type t

val declared : Device.t list -> string list -> t
val ceiled : t -> Device.t list -> 'state Handler.t -> 'state Handler.t
