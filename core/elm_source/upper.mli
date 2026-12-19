(** A capitalised Elm name: a type, a constructor, a segment of a module name. *)
type t [@@deriving eq, show]

(** Why a text is no capitalised name: not a capital letter followed by letters, digits and [_]. *)
type error = Misshaped of string [@@deriving eq, show]

val of_string : string -> (t, [> `Upper of error ]) result
(** A name the code spells itself, or builds from names already parsed; raises [Invalid_argument] for any other. *)
val known : string -> t

val to_string : t -> string
