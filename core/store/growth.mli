(** What an update adds to an app's rights (docs/store.md, "Updates"): an update that only keeps or narrows its rights
    needs no ask; one that grows them asks again, listing only what is new. *)

(** One right an app may gain. *)
type right =
  | Module of string * Handler.Ceiling.access  (** A module it did not have, or [Acts] where it only read. *)
  | Call of string
  | Files of Handler.Ceiling.access  (** Project files, or writing where it only read them. *)
  | Commands
  | Host of string
  | Kind of Apps.App.Kind.t  (** A kind it was not, such as a filesystem agents may write to. *)
  | Program of string * string  (** A server program it did not run: its registry and package. *)
  | Reach of string  (** A host its server did not reach. *)
  | Reach_anywhere
  | Browser
  | Server_files
  | People of Apps.App.people  (** Seeing who is here, or also inviting them. *)
  | Devices of Apps.App.devices  (** Seeing the paired devices, or also pairing them. *)

type t = Kept_or_narrowed | Grown of right * right list

val between : before:Apps.App.t -> after:Apps.App.t -> t

(** The line the consent card shows for a right. *)
val line : right -> string
