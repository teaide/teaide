(** A moment in whole milliseconds since the epoch, written as those milliseconds on the wire. *)
type t

val of_seconds : float -> t
val now : unit -> t
val to_ms : t -> int
val compare : t -> t -> int
val since : t -> t -> Duration.t
val before : t -> Duration.t -> t
val of_json : Yojson.Basic.t -> t
val to_json : t -> Yojson.Basic.t
val t_jsonschema : Yojson.Basic.t
