(** A constructor of a custom type and the types it carries. *)
type constructor = { name : Upper.t; arguments : Type.t list } [@@deriving eq, show]

(** A top-level declaration, each with its doc comment when it has one. *)
type t =
  | Value of { doc : string option; annotation : Type.t option; name : Lower.t; arguments : Pattern.t list; body : Expr.t }
  | Alias of { doc : string option; name : Upper.t; body : Type.t }
  | Custom of { doc : string option; name : Upper.t; constructors : constructor * constructor list }
  | Comment of string  (** A line comment between declarations. *)
[@@deriving eq, show]
