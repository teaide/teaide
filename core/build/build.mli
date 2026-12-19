(** What built this program, fixed when it is compiled: [dune build --profile release] for what people download, any
    other profile for our own builds, the playground and the tests. No setting or variable changes it. *)

(** A development build's evidence: only a development build has a value of it. *)
type development

type t =
  | Release  (** What people download. *)
  | Development of development  (** Our own builds, the playground and the tests. *)

val current : t
