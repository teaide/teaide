(** Changes a model sends instead of a whole module: blocks that each name a piece of the text, copied exactly, and
    what takes its place. A fix of a few lines then costs a few lines of output, not the whole module again. *)

(** One change: the text to find, never empty and found once, and what takes its place. *)
type block = private { search : string; replace : string }

(** The blocks of an answer, at least one, in order. *)
type t = private block * block list

(** The blocks of an answer, each written as
    {v
<<<<<<< SEARCH
the text to find
=======
what takes its place
>>>>>>> REPLACE
v}
    nothing when it has none. A block whose search text is empty is left out. *)
val parse : string -> t option

val prose : string -> string

(** A block as [parse] reads it. *)
val render : search:string -> replace:string -> string

(** Why a block does not apply: its search text is found nowhere, or more than once. *)
type error = Missing of string | Repeated of string

(** The text with every block applied in order, each to what the blocks before it left. *)
val apply : t -> string -> (string, [> `Edits of error ]) result

(** How to ask a model for blocks, in one paragraph. *)
val asked : string
