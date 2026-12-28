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

(** The command an agent runs now, as a person can look at it and end it. *)
module Live : sig
  type command := t

  type t = private {
    key : string;  (** The runtime's own name for this call. *)
    line : string;
    why : string option;  (** The agent's own words for it. *)
    runtime : int option;  (** The runtime's process; none when a tape plays. *)
    began : float;
    mutable lasted : Duration.t;  (** How long it had run when it was last seen. *)
    mutable told : string option;  (** The end of the output, when the runtime tells it. *)
    mutable written : int;
    mutable found : command option;
    mutable pulse : Pulse.t;
  }

  type sight =
    | Unfound  (** It cannot be told from the others the runtime started, or has not begun. *)
    | Found of Pulse.state

  type look = { sight : sight; lasted : Duration.t; output : string option }

  val began : key:string -> line:string -> why:string option -> runtime:int option -> t

  (** The runtime told this much more of its output. *)
  val said : t -> string -> unit

  (** What a terminal would leave on the screen of these bytes, as plain text: no colours, only the last state of a line
      drawn over, and nothing that is not a character. *)
  val readable : string -> string

  val look : process list -> t -> look Lwt.t

  (** Ends the command a look has found. *)
  val skipped : t -> unit Lwt.t
end
