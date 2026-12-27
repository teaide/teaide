(** The programs this process started. *)

(** Collects those that ended even when the system's signal of it never came, for as long as it runs. *)
val collected : unit -> 'a Lwt.t
