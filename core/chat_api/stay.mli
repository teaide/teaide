(** How long the person has been in TeaIDE, in any app: a window with the person at it says so every few seconds. *)
type t

val unseen : t

(** How many seconds one word from a window counts for. *)
val lease : float

val beat : t -> at:float -> t
val spent : t -> at:float -> float

(** A countdown of the person's time in TeaIDE: until when it runs while they are here, how much is left while they are away. *)
type countdown = Counting of { until : float } | Paused of { left : float } | Over

val countdown : t -> from:float -> seconds:float -> at:float -> countdown
val countdown_to_json : countdown -> Yojson.Safe.t
