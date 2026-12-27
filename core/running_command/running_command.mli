(** A command an agent's program runs, seen from outside: its own group of processes under the program's. *)

(** A process as [ps] lists it. *)
type process = {
  pid : int;
  parent : int;
  group : int;
  age : Duration.t;
  spent : Duration.t;  (** The processor time it used. *)
  line : string;
}

type t

val of_ps : string -> process list
val processes : unit -> process list Lwt.t

(** The command [line] that [runtime] began [ago]. None when nothing it runs is surely that command. *)
val find : runtime:int -> line:string -> ago:Duration.t -> process list -> t option

(** The file its output goes to, when it goes to one. *)
val output : t -> string option Lwt.t

(** Ends the command and every program it started, and nothing else: asked first, a second later made to. *)
val ended : t -> unit Lwt.t

(** Whether a silent command does anything. *)
module Pulse : sig
  type command := t
  type t
  type state = Working | Idle of { since : float } | Over

  val first : now:float -> t
  val seen : now:float -> written:int -> command -> process list -> t -> t
  val state : now:float -> t -> state
end
