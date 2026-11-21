(** Where a remote TeaIDE runs: an ssh destination, as [user@host:port/path], [user@host:path], [ssh://user@host:port/path]
    or a bare alias from the person's ssh config, and the folder to open there. *)

(** The machine, as ssh is given it. *)
type host =
  | Name of string  (** A host name, or an alias the ssh config defines (ProxyJump hosts included). *)
  | Ipv4 of string  (** Four dotted numbers. *)
  | Ipv6 of string  (** Without its brackets; a zone after [%] is kept. *)

type t = private {
  user : string option;
  host : host;
  port : int option;
  path : string option;  (** Absolute, under the home folder ([~/…]), or relative to it. *)
}

type error =
  | Empty
  | Bad_user of string  (** Empty, or with a character ssh would read as something else. *)
  | Bad_host of string  (** Empty, starting with [-], or with a character no host name has. *)
  | Bad_port of string  (** Not a number from 1 to 65535. *)
  | Bad_path of string  (** Empty after the separator, or with a control character. *)
  | Unbracketed_ipv6 of string  (** An IPv6 address must be written in brackets: [[::1]]. *)

val make : ?user:string -> ?port:int -> ?path:string -> host -> (t, [> `Target of error ]) result
val parse : string -> (t, [> `Target of error ]) result
val to_string : t -> string
val host_text : t -> string
val key : t -> string
val ssh : t -> string list
val json_of_error : error -> Yojson.Safe.t
