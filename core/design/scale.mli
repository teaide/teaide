(** The spacing and type scales and the pane inset a critique judges against: Carbon's, or those a project's
    [DESIGN.md] writes in a fenced [tokens] block ([spacing: 2 4 8 …], [type: 12 14 16 …] and [inset: 16], in pixels). *)

(** Where a scale comes from. *)
type source = Carbon | Design_md

type t = private {
  spacing : float list;
  type_sizes : float list;
  inset : float;  (** How far text keeps from the side edges of its pane or region. *)
  source : source;
}

(** A value that is not on a scale, and the step nearest to it. *)
type off = { value : float; nearest : float }

val carbon : t
val of_design_md : string -> t
val tokens : spacing:float list -> type_sizes:float list -> inset:float -> string
val off : float list -> float -> off option
