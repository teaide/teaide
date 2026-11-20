(** The toolchain a project builds with: which opam switch, and the environment its tools run in. *)

(** Where the project's toolchain comes from. *)
type source =
  | Configured of string  (** The opam switch [.teaide/toolchain.json] names. *)
  | Local of string  (** The project's own switch, the [_opam] folder in this directory. *)
  | Inherited  (** The environment TeaIDE was started in. *)

type t = private {
  source : source;
  prefix : string option;  (** The switch's folder ([OPAM_SWITCH_PREFIX]), when there is one. *)
  environment : (string * string) list;  (** The variables the switch sets; empty when inherited. *)
}

type error =
  | Unreadable_config of { path : string; report : string }  (** The system's report. *)
  | Malformed_config of string  (** [.teaide/toolchain.json] is not [{"opam_switch": "<name or folder>"}]; its path. *)
  | Opam_missing  (** A switch is asked for, but [opam] is not on PATH. *)
  | Opam_refused of { switch : string; status : int; output : string }  (** [opam env] failed for the switch. *)
  | Environment_malformed of string  (** [opam env --sexp] printed something else; the first unreadable part. *)

(** The project's toolchain set in this process, or the inherited one and why the project's could not be. *)
type adoption = Adopted of t | Fallen_back of { inherited : t; error : error }

val detect : string -> (t, [> `Toolchain of error ]) result
val inherited : unit -> t
val apply : t -> unit
val adopt : string -> adoption
val environment_of_sexp : string -> ((string * string) list, [> `Toolchain of error ]) result
val holds : t -> string -> string option
val json_of_source : source -> Yojson.Safe.t
val json_of_error : error -> Yojson.Safe.t
