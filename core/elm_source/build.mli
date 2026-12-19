(** Short ways to write the tree from names the code spells itself (see [Lower.known]). *)

val variable : string -> Expr.t
val value : string -> string -> Expr.t
val constructor : ?qualifier:string -> string -> Expr.t

(** The function applied to the arguments; the function alone when there are none. *)
val apply : Expr.t -> Expr.t list -> Expr.t

val named : ?qualifier:string -> string -> Type.t list -> Type.t

(** [a -> b -> c] from [[a; b]] and [c]. *)
val arrows : Type.t list -> Type.t -> Type.t

val bound : string -> Pattern.t
val matching : ?qualifier:string -> string -> Pattern.t list -> Pattern.t
val exposed_value : string -> Exposing.item
val exposed_type : string -> Exposing.item
val exposed_open : string -> Exposing.item
val import : ?alias:string -> ?exposing:Exposing.t -> string -> Import.t
