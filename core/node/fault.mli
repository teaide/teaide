(** A refusal of the daemon's protocol, [{"code": …, …}]: its code, and the fields that code tells. *)

type t = {
  code : string;
  verb : string option;
  flag : string option;
  argument : string option;
  value : string option;
  expected : string option;
  given : string option;
  text : string option;
  local : string option;
  remote : string option option;  (** The other machine's platform; null where it is not known. *)
  local_protocol : int option;
  remote_protocol : Derived.Foreign.t option;
  project : string option;
  host : string option;
  path : string option;
  missing : string option;
  status : Derived.Foreign.t option;  (** An exit code, or a line of HTTP. *)
  build : string option;
  output : string option;
  report : string option;
  problem : Derived.Foreign.t option;
  fix : string option;
  file : string option;
}

(** A refusal that tells nothing but its code; the others are built from it. *)
val coded : string -> t

val json : t -> Yojson.Safe.t

(** A refusal another daemon sent, read as far as it fits. *)
val read : Yojson.Safe.t -> t option

(** Its code, or [failed]. *)
val code : Yojson.Safe.t -> string
