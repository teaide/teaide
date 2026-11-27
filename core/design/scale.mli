(** The spacing and type scales a critique judges against: Carbon's, or those a project's [DESIGN.md] writes in a
    fenced [tokens] block ([spacing: 2 4 8 …] and [type: 12 14 16 …], in pixels). *)

(** Where a scale comes from. *)
type source = Carbon | Design_md

type t = private { spacing : float list; type_sizes : float list; source : source }

(** A value that is not on a scale, and the step nearest to it. *)
type off = { value : float; nearest : float }

val carbon : t
val of_design_md : string -> t
val tokens : spacing:float list -> type_sizes:float list -> string
val off : float list -> float -> off option
