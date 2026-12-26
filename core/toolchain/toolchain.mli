(** The toolchain a project builds with: which opam switch, and the environment its tools run in. *)

(** What [.teaide/toolchain.json] asks for. *)
module Config : sig
  type t =
    | Opam_switch of string  (** [{"opam_switch": "<name or folder>"}]. *)
    | Command of { program : string; arguments : string list }  (** [{"command": ["nix", "develop", "-c"]}]: every OCaml command and shell command runs after it. *)

  val path : string
  val arguments : t Derived.arguments
  val saved : project:string -> t -> (unit, string) result
  val of_string : string -> (t, string) result
  val to_string : t -> string
end

(** Where the project's toolchain comes from. *)
type source =
  | Configured of string  (** The opam switch [.teaide/toolchain.json] names. *)
  | Prefixed of { program : string; arguments : string list }  (** The command prefix [.teaide/toolchain.json] names. *)
  | Local of string  (** The project's own switch, the [_opam] folder in this directory. *)
  | Inherited  (** The environment TeaIDE was started in. *)

type t = private {
  source : source;
  prefix : string option;  (** The switch's folder ([OPAM_SWITCH_PREFIX]), when there is one. *)
  environment : (string * string) list;  (** The variables the switch sets; empty when inherited. *)
}

type error =
  | Unreadable_config of { path : string; report : string }  (** The system's report. *)
  | Malformed_config of { path : string; reason : string }  (** [.teaide/toolchain.json] is not one of the forms of {!Config.t}. *)
  | Opam_missing  (** A switch is asked for, but [opam] is not on PATH. *)
  | Opam_refused of { switch : string; status : int; output : string }  (** [opam env] failed for the switch. *)
  | Environment_malformed of string  (** [opam env --sexp] printed something else; the first unreadable part. *)

(** The project's toolchain set in this process, or the inherited one and why the project's could not be. *)
type adoption = Adopted of t | Fallen_back of { inherited : t; error : error }

(** Whether the toolchain holds every library the project's dune files use. *)
type readiness =
  | Ready  (** Its switch has them all. *)
  | Unchecked  (** No switch folder to look in: a command prefix, or no opam switch. *)
  | Missing of { switch : string; libraries : string * string list }  (** The switch's name and the libraries it lacks. *)

val detect : string -> (t, [> `Toolchain of error ]) result
val inherited : unit -> t
val apply : t -> unit
val adopt : string -> adoption
val readiness : t -> string -> readiness
val remedy : switch:string -> string list -> string
val shell : root:string -> string -> string

(** The command prefix [.teaide/toolchain.json] names for the project, a program and its first arguments. *)
val prefix : string -> (string * string list) option

val wrapped : root:string -> string -> string list -> string * string list
val environment_of_sexp : string -> ((string * string) list, [> `Toolchain of error ]) result
val holds : t -> string -> string option
val source_to_json : source -> Yojson.Basic.t
val source_jsonschema : Yojson.Basic.t
val json_of_error : error -> Yojson.Safe.t
val said : error -> string
