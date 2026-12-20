(** What a screenshot shows: a page served on this machine, a file of the caller's tree drawn as a page, or a widget
    TeaIDE runs. Nothing else is reachable: pages load only from loopback and the caller's files. *)

type t = private
  | Page of string  (** An http(s) address on localhost, 127.0.0.0/8 or [::1]. *)
  | File of string  (** A path inside the caller's tree, without [..]. *)
  | Widget of string  (** A widget's module name. *)

val page : string -> t option
val file : string -> t option
val widget : string -> t option
val describe : t -> string

(** Where a request of a page goes. *)
type reach = Loopback | Elsewhere

val reach : string -> reach

(** Where a request to a host and its port, such as [127.0.0.1:3000], goes. *)
val of_authority : string -> reach
