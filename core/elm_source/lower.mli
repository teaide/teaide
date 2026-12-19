(** A lowercase Elm name: a value, an argument, a field, a type variable. *)
type t [@@deriving eq, show]

(** Why a text is no lowercase name: a keyword, or not a lowercase letter followed by letters, digits and [_]. *)
type error = Reserved of Keyword.t | Misshaped of string [@@deriving eq, show]

val of_string : string -> (t, [> `Lower of error ]) result
(** A name the code spells itself, or builds from names already parsed; raises [Invalid_argument] for any other. *)
val known : string -> t

val to_string : t -> string
