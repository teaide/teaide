(** What a project's files say of the OCaml it builds with: the bounds in [dune-project], its opam files, its
    lockfiles and [dune.lock], the switch whose compiler [_build/log] shows, and the libraries its dune files use. *)

(** How a version must stand against a bound's. *)
type relation = Equal | Not_equal | At_least | Above | At_most | Below

type t = {
  bounds : (relation * Version.t) list;  (** All must hold; an [or] in the files sets none. *)
  built_by : string option;  (** The prefix of the switch whose compiler last built the project. *)
  libraries : string list;  (** The libraries its dune files use, by their first name ([lwt] for [lwt.unix]). *)
}

val read : string -> t
