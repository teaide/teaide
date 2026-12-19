(** An Elm module name: capitalised names joined by dots, such as [Json.Decode]. *)
type t [@@deriving eq, show]

(** Why a text is no module name: the segment that is no capitalised name. *)
type error = Misshaped of string [@@deriving eq, show]

val of_string : string -> (t, [> `Module_name of error ]) result
(** A name the code spells itself, or builds from names already parsed; raises [Invalid_argument] for any other. *)
val known : string -> t

val to_string : t -> string
