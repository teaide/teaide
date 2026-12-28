(** The project's core lock, [.teaide/core.lock]: which core runs on a project, so that a second one attaches to it
    instead of writing the log alongside. *)

(** Where the core that holds the lock is. *)
type whereabouts =
  | Starting  (** It took the lock and is not serving yet. *)
  | Serving of string  (** It serves at this address, as it printed it. *)

(** The core that holds the lock: its process, when it took the lock (seconds since the epoch), where it is, and the
    TeaIDE home it keeps the machine's data in (none from a core that did not say). *)
type holder = { pid : int; since : float; at : whereabouts; home : string option }

(** The lock this core holds. *)
type t

(** What taking the lock came to: this core holds it, or a live core already does. *)
type taken = Held of t | Running of holder

(** What the lock file holds now: a live core, or nothing that runs (no file, a dead process, an address that does
    not answer). *)
type standing = Live of holder | Stale

type error = Unwritable of string  (** The lock could not be made; the system's report. *)

val take : project:string -> home:string -> (taken, [> `Lock of error ]) result
val current : project:string -> standing

(** How the core another one follows went: before it served, which leaves the lock to take, or after. *)
type gone = Never_served | Left

val followed : project:string -> served:(holder -> string -> unit) -> holder -> gone
val serving : t -> string -> unit
val release : t -> unit
