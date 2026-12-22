(** A Host of the person's ssh config as [ssh -G] resolves it, for the person's own Connect over SSH sheet (board O):
    never told to a model unasked, as the hub's gate reads it as the contents of [~/.ssh/config]. *)

(** The port a host is reached on: ssh's own, or one the config names. *)
type port = Ssh_default | Port of int

type t = private {
  alias : string;
  user : string option;
  address : string option;  (** The host name ssh reaches. *)
  port : port;
  through : string option;  (** The hosts it jumps through, as ProxyJump says them. *)
  key : string option;  (** The first identity file that exists, as the config or ssh's defaults name it, with [~] for the home folder. *)
}

(** One host from [ssh -G]'s lines; [exists] tells which identity files are there. *)
val of_options : home:string -> exists:(string -> bool) -> alias:string -> string -> t

(** Every Host alias of [~/.ssh/config] under [home], each through [ssh -G]. *)
val all : home:string -> t list Lwt.t

val to_json : t -> Yojson.Basic.t
