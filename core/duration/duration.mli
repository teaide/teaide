(** A span of time, never negative: a wait, a limit, how long something took, or how long since the epoch. On the wire it
    is whole milliseconds. *)

type t

(** To the nearest millisecond; a negative span is none. *)
val of_seconds : float -> t

val of_ms : int -> t
val zero : t
val to_seconds : t -> float
val to_ms : t -> int

val compare : t -> t -> int
val add : t -> t -> t

(** Since the epoch. *)
val now : unit -> t

(** From the earlier time to the later, both in seconds since the epoch. *)
val between : float -> float -> t

val sleep : t -> unit Lwt.t

(** What the work answers, or [late] once the span is over; the other is cancelled. *)
val timeout : t -> late:'a -> 'a Lwt.t -> 'a Lwt.t

(** For people: [120 s], [10 min], [200 ms]. *)
val said : t -> string

val of_json : Yojson.Basic.t -> t
val to_json : t -> Yojson.Basic.t
val t_jsonschema : Yojson.Basic.t
