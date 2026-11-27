(** A skill: a folder whose [SKILL.md] names it and says when it helps, in front matter, with reference files beside
    it that an agent reads when it needs them. A skill is text: nothing in its folder is ever run. *)

(** A skill's name: lowercase words of letters and digits joined by single hyphens, at most 64 characters. *)
module Name : sig
  type t

  val of_string : string -> t option
  val to_string : t -> string
end

(** Where a skill comes from; a later place hides a skill of the same name from an earlier one. *)
module Source : sig
  type t =
    | Built_in  (** Shipped with TeaIDE. *)
    | Person  (** The person's [<config>/skills/]. *)
    | Org  (** The organization's workspace, [<config>/org/skills/]. *)
    | Project  (** The project's [.teaide/skills/]. *)

  val rank : t -> int
  val to_string : t -> string
end

(** The front matter of a [SKILL.md]: [name], [description] and, optionally, the [globs] of files whose work brings
    the skill's whole text into an agent's prompt. Other keys are kept out. *)
module Manifest : sig
  (** Why a front matter was refused. *)
  type error =
    | No_front_matter  (** The file does not start with a [---] line. *)
    | Unterminated  (** No [---] line closes it. *)
    | Not_a_key of string  (** A line that is not [key: value], a list item or an indented continuation. *)
    | Repeated of string  (** A key given twice. *)
    | Missing of string  (** [name] or [description] is absent or empty. *)
    | Bad_name of string
    | Long_description of int  (** More than 1024 bytes. *)
    | Bad_glob of string

  type t = private { name : Name.t; description : string; globs : Assist.Glob.t list }

  val make : name:Name.t -> description:string -> globs:Assist.Glob.t list -> (t, [> `Manifest of error ]) result
  val parse : string -> (t * string, [> `Manifest of error ]) result
  val render : t -> body:string -> string
end

(** One skill as found: its front matter, where it comes from, its folder and the body of its [SKILL.md]. *)
type t = private { manifest : Manifest.t; source : Source.t; folder : string; body : string }

(** Why a folder is not a skill. *)
type error =
  | Unreadable of string  (** No readable [SKILL.md]. *)
  | Misnamed of { folder : string; name : string }  (** The folder is not called by the skill's name. *)
  | Invalid of Manifest.error

val read : Source.t -> string -> (t, [> `Skill of error ]) result
val name : t -> string

(** Why a file of a skill cannot be read. *)
type file_error =
  | Outside of string  (** The path is absolute, has [..] or an empty part, or leads out of the skill's folder. *)
  | Absent of string
  | Not_text of string  (** It holds a NUL byte. *)
  | Too_large of { path : string; bytes : int }

val files : t -> string list
val file : t -> string -> (string, [> `Skill_file of file_error ]) result
