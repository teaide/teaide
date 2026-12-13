(** Where a relayed call acts: a path inside the calling agent's own lane, or nowhere. A call names its agent by the
    link it came on, never by its arguments, and a path that is absolute or climbs out of the lane is refused. *)

type t = private { agent : string; lane : string; path : string  (** Relative to the lane, without [.] or [..]. *) }

type refusal =
  | Unknown_agent of string  (** No lane is kept for this agent here. *)
  | Absolute of string
  | Outside_lane of string  (** It climbs above the lane with [..]. *)
  | Empty_path

(** The lanes kept here, by agent key, and the agent the link names. *)
val resolved : lanes:(string * string) list -> agent:string -> string -> (t, refusal) result

(** The path on disk: the lane's folder, then the path. *)
val absolute : t -> string

val explained : refusal -> string
