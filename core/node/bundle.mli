(** The files one TeaIDE build runs from ([bin/teaide], [bin/teaide-mcp], the shell under [www/]) and their SHA-256
    manifest, which names the build and lets a remote check every file it received. The install and probe scripts take
    a home and build of [A-Za-z0-9._/-] only, as [Cli] admits them, so they need no quoting in any remote shell. *)

(** An operating system and processor, as [uname -sm] names them, lowercased. *)
module Platform : sig
  type t = private { os : string; arch : string }

  val local : unit -> t
  val of_uname : string -> t option
  val to_string : t -> string
end

type t = private {
  files : (string * string) list;  (** Each file's path in the bundle and where it is here. *)
  manifest : string;  (** [sha256sum] lines, sorted by path. *)
  build : string;  (** The manifest's SHA-256. *)
}

type error =
  | Part_missing of string  (** A part of the build was not found next to the running program. *)
  | Unreadable of { path : string; report : string }

val local : executable:string -> (t, [> `Bundle of error ]) result
val shell : executable:string -> string option
val build_of_manifest : string -> string
val stage : t -> string
val install_script : home:string -> build:string -> string
val probe_script : home:string -> string
val json_of_error : error -> Yojson.Safe.t
