(** Identifiers the server mints: a fixed prefix and 32 lowercase hex digits. *)

module type S = sig
  type t

  val fresh : (int -> string) -> t
  val of_string : string -> t option
  val to_string : t -> string
  val equal : t -> t -> bool
  val to_json : t -> Yojson.Safe.t
  val of_json : string -> Yojson.Safe.t -> (t, [> `Cloud_wire of Decode.error ]) result
end

(** The text, when it is exactly [digits] lower-case hex digits. *)
val hex : int -> string -> string option

module Make (_ : sig
  val prefix : string
end) : S
