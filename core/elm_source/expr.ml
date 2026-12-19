(** A float Elm can write: neither infinite nor NaN. *)
module Finite : sig
  type t [@@deriving eq, show]

  val of_float : float -> t option
  val to_float : t -> float
end = struct
  type t = float [@@deriving eq, show]

  let of_float value = match Float.classify_float value with FP_infinite | FP_nan -> None | FP_normal | FP_subnormal | FP_zero -> Some value
  let to_float t = t
end

(** An Elm expression. *)
type t =
  | Variable of Lower.t
  | Value of Module_name.t * Lower.t  (** [Decode.string] *)
  | Constructor of { qualifier : Module_name.t option; name : Upper.t }  (** [Just], [Widget.Across] *)
  | Field of Lower.t * Lower.t  (** [record.field] *)
  | String of string
  | Int of int
  | Float of Finite.t
  | Apply of t * t * t list  (** A function and its arguments, one at least. *)
  | Append of t * t  (** [a ++ b] *)
  | Pipe of t * t * t list  (** [a |> f |> g], one stage at least. *)
  | Record of (Lower.t * t) list
  | List of t list
  | Tuple of t * t * t option  (** A pair or a triple. *)
  | Lambda of Pattern.t * Pattern.t list * t
  | Case of t * (Pattern.t * t) * (Pattern.t * t) list
  | Let of (Lower.t * t) * (Lower.t * t) list * t
[@@deriving eq, show]
