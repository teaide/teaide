(** A release of TeaIDE on its way to a host, as the daemon tells it while [teaide remote] waits. *)

(** How it gets there. *)
type carried =
  | Fetched_there  (** The host downloads it. *)
  | Fetched_here  (** This machine downloads it and copies it over ssh. *)

type t = { version : string; platform : string; carried : carried }

val of_json : Yojson.Basic.t -> t
val to_json : t -> Yojson.Basic.t
val equal : t -> t -> bool

(** The progress line, such as [Installing TeaIDE 0.1.4 for Linux x86_64 on host: it downloads it…]. *)
val said : host:string -> t -> string
