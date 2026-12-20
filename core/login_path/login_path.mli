(** The person's PATH as their login shell sets it, so a core started from a desktop or a bare shell still finds the
    programs they have, such as dune from opam. *)

(** The PATH entries of [current] first, then those of [login] it lacks, each once. *)
val merged : current:string -> login:string -> string

(** Asks the person's login shell for its PATH once, within a few seconds, and puts the entries the core's PATH lacks
    after it, for every program and agent the core runs. A core whose PATH already came this way asks nothing. *)
val adopted : unit -> unit Lwt.t
