(** A name a module exposes or an import brings in. *)
type item =
  | Value of Lower.t
  | Type of Upper.t  (** The type without its constructors. *)
  | Type_open of Upper.t  (** [T(..)]: the type with its constructors. *)
[@@deriving eq, show]

(** What a module exposes: everything, or the names listed (one at least). *)
type t = Everything | Only of item * item list [@@deriving eq, show]

let exposes t name =
  match t with
  | Everything -> `Exposed
  | Only (first, rest) -> if List.exists (equal_item (Value name)) (first :: rest) then `Exposed else `Hidden
