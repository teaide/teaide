(** A chat's shell command, run in the chat's own checkout under the system's sandbox (Seatbelt, or bwrap on Linux):
    no copy of the project, no network, secrets out of reach but for the skills beside them, git's and the tools' own settings read-only. git tells
    what the command changed, so each file can be put back. *)

(** A folder in a git repository that has a commit: what a command changes there can be told and put back. *)
module Checkout : sig
  type t

  val of_folder : string -> t option Lwt.t
end

(** What a command may change in the checkout. *)
type writing =
  | Nothing
  | Files  (** Its files, but for the settings of git, TeaIDE and other tools. *)

type ending =
  | Exited of Exit_status.t
  | Overran of Duration.t  (** Killed at its time limit. *)
  | Halted  (** Killed because the turn ended. *)

(** What the command changed; files git ignores and files over 8 MB are left out. *)
type record =
  | Recorded of Tools.change list
  | Untold  (** git did not answer in time. *)

type t = {
  output : string;  (** Stdout and stderr together, valid UTF-8, its start only when it is long. *)
  ending : ending;
  record : record;
}

type error =
  | No_sandbox  (** Neither [sandbox-exec] nor [bwrap] is on this machine. *)
  | Barred of string  (** The system does not let the sandbox start, in the sandbox's own words. *)

(** When a command is killed. *)
type limits = { within : Duration.t; halted : unit Lwt.t }

(** What the own shell of a runtime is told to leave alone while it works in a checkout, as real paths: what a command
    here may not read, and the settings it may not change. git's own are not named: a runtime keeps those itself. *)
module Closed : sig
  type t = { secret : string list; fixed : string list }

  val of_checkout : Checkout.t -> t Lwt.t
end

(** What a path means to a checkout. *)
type place =
  | Its_file
  | Setting  (** Of git, TeaIDE or another tool. *)
  | Outside

val place : Checkout.t -> string -> place

(** The files of a checkout as last looked at, to tell what somebody else's tool changed since. *)
module Watched : sig
  type t

  val of_checkout : Checkout.t -> t Lwt.t
  val looked : t -> unit Lwt.t

  (** What changed since the last look, which this is one of. *)
  val changed : t -> record Lwt.t
end

val run : Checkout.t -> writing -> limits -> string -> (t, [> `Checkout_shell of error ]) result Lwt.t
