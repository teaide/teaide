(** An import: the module, the name it goes by, what it brings in unqualified. *)
type t = { name : Module_name.t; alias : Upper.t option; exposing : Exposing.t option } [@@deriving eq, show]
