(** An operating system and processor, as [uname -s] and [uname -m] name them. *)

(** The system, as [uname -s] says it. *)
module Os : sig
  type t = Linux | Darwin [@@deriving eq, enumerate]

  val of_json : Yojson.Basic.t -> t
  val to_json : t -> Yojson.Basic.t
end

(** The processor, as [uname -m] says it: Linux calls 64-bit ARM [aarch64], macOS [arm64]. *)
module Machine : sig
  type t = X86_64 | Aarch64 | Arm64 [@@deriving eq, enumerate]

  val of_json : Yojson.Basic.t -> t
  val to_json : t -> Yojson.Basic.t
end

type t = { os : Os.t; machine : Machine.t } [@@deriving eq, enumerate]

(** What [uname] said that names no platform here, as it said it. *)
type error = Unknown_os of string | Unknown_machine of string

val of_uname : os:string -> machine:string -> (t, [> `Platform of error ]) result
val local : unit -> (t, [> `Platform of error ]) result

(** As a bundle's file is named, [linux-x86_64]. *)
val to_string : t -> string

(** As a person reads it, [Linux x86_64]. *)
val said : t -> string

val explained : error -> string
