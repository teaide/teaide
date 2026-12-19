(** A refusal of the daemon's protocol, [{"code": …, …}]: its code, and the fields that code tells. *)

(** What a refusal is, as its [code] says it. *)
module Code : sig
  type t =
    | Auth_failed
    | Bad_id
    | Bad_request
    | Bad_value
    | Bad_user
    | Bad_host
    | Bad_port
    | Bad_path
    | Unbracketed_ipv6
    | Binary_mismatch
    | Build_incomplete
    | Build_unreadable
    | Bundle_failed
    | Checksum_mismatch
    | Core_closed
    | Core_failed
    | Core_refused
    | Core_unreachable
    | Daemon_failed
    | Daemon_unreachable
    | Disconnected
    | Extra_argument
    | Failed
    | Folder_missing
    | Host_key_changed
    | Host_key_unknown
    | Host_offline
    | Host_unreachable
    | Install_failed
    | Missing_argument
    | Missing_value
    | No_daemon
    | Not_a_directory
    | Ssh_failed
    | Target_empty
    | Tool_refused
    | Unknown_flag
    | Unknown_host
    | Unknown_project
    | Unknown_verb

  val of_json : Yojson.Basic.t -> t
  val to_json : t -> Yojson.Basic.t
end

type t = {
  code : string;  (** As written, which may be a code of a newer build. *)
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
val coded : Code.t -> t

val json : t -> Yojson.Safe.t

(** A refusal another daemon sent, read as far as it fits. *)
val read : Yojson.Safe.t -> t option

(** Its code, if it is a refusal with a code this build knows. *)
val code : Yojson.Safe.t -> Code.t option
