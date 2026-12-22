(** How far a connection to a host has come while it is made, as the person watches it (board O, "Connecting to"). *)

(** How much of a release has reached the host: its bytes there now, and its whole size when the download site says it. *)
type moved = { arrived : int; whole : int option }

(** A release on its way, and how much of it is there. *)
type installing = { release : Installing.t; moved : moved option }

type t =
  | Signing_in  (** ssh signs in with the person's keys. *)
  | Installing of installing  (** TeaIDE goes on to the host. *)
  | Starting  (** TeaIDE starts there. *)

val to_json : t -> Yojson.Basic.t
val of_json : Yojson.Basic.t -> t
val equal : t -> t -> bool

(** The release on its way, while one is. *)
val release : t -> Installing.t option
