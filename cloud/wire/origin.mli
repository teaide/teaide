(** An origin: the cloud server's, or the address a core serves on. Plain HTTP never reaches a host on the internet. *)

(** Where a host is, judged from its name alone. *)
type place =
  | Loopback  (** [localhost], [*.localhost] or 127.0.0.0/8: this machine. *)
  | Local_network  (** A private, shared or link-local IPv4 address, or a [.local], [.internal], [.lan], [.home.arpa] or one-label name. *)
  | Internet  (** Any other host. *)

type t = private
  | Secure of { host : string; port : int; place : place }  (** [https://]: TLS checked against the system's roots and the host name. *)
  | Plain of { host : string; port : int }  (** [http://], only ever to a [Loopback] or [Local_network] host. *)

val of_string : string -> t option
val to_string : t -> string
val authority : t -> string
val to_json : t -> Yojson.Safe.t
val of_json : string -> Yojson.Safe.t -> (t, [> `Cloud_wire of Decode.error ]) result
