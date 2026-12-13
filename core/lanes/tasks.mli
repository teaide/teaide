(** A room's plan: tasks the agents write and anyone here may retitle, each open or held by one agent. A held task
    names what it holds (files or top-level definitions) and the lease it is held by. Every change of a claim takes
    the plan's next lease, so leases only grow, and a change made on a lease the task has moved past is refused. *)

type claim =
  | Open
  | Held of { agent : string; holds : string list; lease : Lease.t }  (** [agent] is the room agent's key. *)

type task = private { number : int; title : string; claim : claim }

type t

val empty : t
val tasks : t -> task list

(** The plan's last lease, if any claim was made. *)
val last : t -> Lease.t option

(** Why the plan refuses a change. *)
type refusal =
  | Unknown_task of int
  | Untitled
  | Stale of { task : int; seen : Lease.t; current : Lease.t }  (** Acted on a lease the task has moved past. *)
  | Held_by of { task : int; agent : string }  (** Held already; only the lease it is held by moves it. *)

val written : title:string -> t -> (t * int, refusal) result
val retitled : int -> title:string -> t -> (t, refusal) result

(** An agent takes an open task, or sets what it holds of a task it holds, by the lease it holds it by. *)
val claimed : int -> agent:string -> holds:string list -> seen:Lease.t option -> t -> (t * Lease.t, refusal) result

(** A claim that moved: from whom, by which lease, and the lease it is held by now. *)
type moved = { task : int; from : string option; before : Lease.t option; lease : Lease.t }

(** A person gives a task to an agent: an open one, or a held one by the lease they saw; what it holds goes with it. *)
val given : int -> agent:string -> seen:Lease.t option -> t -> (t * moved, refusal) result

(** Evidence that an agent holds a task by its current lease. *)
type held

val acting : int -> agent:string -> lease:Lease.t -> t -> (held, refusal) result
val held_lease : held -> Lease.t

(** The agent that holds a file or a definition by name, and its lease. *)
val holder : t -> string -> (string * Lease.t) option
