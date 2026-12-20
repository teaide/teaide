(** Another TeaIDE's process that this person's TeaIDE may stop and take over: the process is this user's and runs a
    TeaIDE core or daemon. *)

type t

(** What the process runs. *)
type role = Core | Daemon

(** How a running TeaIDE's build stands next to this one's. *)
type build =
  | Same  (** The same build. *)
  | Other  (** Another build, or an older one that does not say its build. *)
  | Unknown  (** This TeaIDE does not know its own build: it runs without its bundle. *)

val compared : ours:string option -> theirs:string option -> build
val described : uid:int -> pid:int -> role -> string -> t option
val of_process : pid:int -> role -> t option
val stopped : project:string -> t -> unit Lwt.t
val ended : t -> unit Lwt.t
val terminated : t -> unit Lwt.t
