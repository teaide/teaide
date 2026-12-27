(** One build's files ([bin/teaide], [bin/teaide-mcp], [bin/rg] when a release ships it, [www/]) and their SHA-256 manifest; install scripts take paths of [A-Za-z0-9._/-] only. *)

type t = private {
  files : (string * string) list;  (** Each file's path in the bundle and where it is here. *)
  manifest : string;  (** [sha256sum] lines, sorted by path. *)
  build : string;  (** The manifest's SHA-256. *)
}

type error =
  | Part_missing of string  (** A part of the build was not found next to the running program. *)
  | Unreadable of { path : string; report : string }

(** A folder a core reads as it runs, found beside its program: in a macOS app's [Contents/Resources], at an installed
    tree's root, or in dune's [_build/default]. *)
type part = Shell | Packs | Skills

val local : executable:string -> (t, [> `Bundle of error ]) result
val folder : executable:string -> part -> string option
val build_of_manifest : string -> string
val stage : t -> string
val install_script : home:string -> build:string -> string

(** What a host's probe found: its platform, and the version and manifest of the build its [current] points to. *)
type probed = { platform : (Platform.t, [ `Platform of Platform.error ]) result; version : string option; manifest : string option }

val probe_script : home:string -> string
val probed : string -> probed option

(** The rest of a tarball of [whole] bytes, once the host holds its first [from]. *)
type piece = { from : int; whole : int }

(** Where a release's tarball comes from on the host: downloaded there, or its rest read from the script's input. *)
type source = Fetched | Piped of piece

(** Prints how many bytes of the tarball of this [digest] the host holds from earlier tries. *)
val arrived_script : home:string -> digest:string -> string

(** Installs a release's tarball as a build, after checking it against its SHA-256 [digest]; its manifest is made there.
    It fetches into [work], writes its pid there, and on TERM stops the download and removes [work], so nothing of it stays.
    What arrived is kept for the next try, whichever way it comes, also after the link to the host was lost. *)
val release_script : home:string -> work:string -> published:Published.t -> digest:string -> source -> string

(** What an install script said last. *)
type outcome = Installed | Unfetched  (** Not all of it arrived. *) | Mismatched  (** It did not match its SHA-256. *)

val outcome : string -> outcome option
val json_of_error : error -> Yojson.Safe.t
