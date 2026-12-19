(** A span of time in whole milliseconds, never negative, written as its milliseconds on the wire. *)
type t

val of_seconds : float -> t
val of_ms : int -> t
val zero : t
val to_seconds : t -> float
val to_ms : t -> int
val compare : t -> t -> int
val add : t -> t -> t
val now : unit -> t
val between : float -> float -> t
val sleep : t -> unit Lwt.t
val timeout : t -> late:'a -> 'a Lwt.t -> 'a Lwt.t
val said : t -> string
val of_json : Yojson.Basic.t -> t
val to_json : t -> Yojson.Basic.t
val t_jsonschema : Yojson.Basic.t
