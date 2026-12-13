(** One chat a guest can be held to, by its key: [goal:g1] or [thread:c1], with the project it shows in after an [@]
    ([goal:g1@sqlgg]), as a chat's presence item names it. *)

type t
type error = Unknown_chat of string

val of_key : string -> (t, [> `Room of error ]) result
val to_key : t -> string
val session : t -> Protocol.session_ref

val project : t -> string option
(** The project the key names after its [@], if it names one. *)

val names : t -> string -> t option
(** The same chat named by another key, such as a presence item: its session matches, whatever project it names. *)
