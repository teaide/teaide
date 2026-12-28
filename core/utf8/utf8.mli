(** Text made of a program's raw bytes. *)

(** The bytes as valid UTF-8, each broken character replaced. *)
val of_raw : string -> string

(** How much of a text is kept. *)
module Size : sig
  type t

  val bytes : int -> t
  val kib : int -> t
end

(** At most the first [Size.t] of a text, ending on a whole character. *)
val first : Size.t -> string -> string
