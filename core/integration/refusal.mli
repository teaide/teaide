(** A tool's plain refusal: a code a program can match and words a person or a model reads. *)

type t = { code : string; report : string }

val to_json : t -> Yojson.Basic.t
val of_json : Yojson.Basic.t -> t
val given : string -> 'a Derived.arguments -> Yojson.Safe.t -> ('a, Yojson.Safe.t) result
(** The arguments sent to the tool of this name, or its refusal of them. *)

val answer : string -> string -> ('answer, Yojson.Safe.t) result Lwt.t

val shown : Yojson.Safe.t -> string
(** A refusal in one line, whatever tool made it: its code, or itself when it is plain words. *)
