(** A tool's plain refusal: a code a program can match and words a person or a model reads. *)

type t = { code : string; report : string }

val to_json : t -> Yojson.Basic.t
val of_json : Yojson.Basic.t -> t
val answer : string -> string -> ('answer, Yojson.Safe.t) result Lwt.t
