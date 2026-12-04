(** What the project's recent commits say of its files: which changed lately, and how often. *)

type t

val empty : t

(** From the last 300 commits of the repository at the root; [empty] outside one. *)
val read : string -> t

(** Where the file comes among the files the newest commits changed, from 0; none when they did not change it. *)
val recency : t -> string -> int option

(** How many of those commits changed the file. *)
val churn : t -> string -> int
