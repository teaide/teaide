(** A CODEOWNERS file as GitHub reads it: its rules in file order, and the lines it skips with the reason. *)

(** A path pattern with GitHub's gitignore-like rules: [*], [**], [?], anchoring and directory patterns; no [!] and no [[...]]. *)
module Pattern : sig
  type t

  val to_string : t -> string
end

(** Who owns a path: [@user], [@org/team] or an email address. *)
module Owner : sig
  type t

  (** Why a text is not an owner. *)
  type error = Malformed of string  (** Neither [@name], [@org/team] nor an email address. *)

  val of_string : string -> (t, [> `Owner of error ]) result
  val to_string : t -> string
end

(** A pattern and its owners, none meaning the paths it matches have no owner; [line] is 1-based. *)
type rule = private { pattern : Pattern.t; owners : Owner.t list; line : int }

(** Why GitHub skips a line. *)
type why =
  | Negation  (** The pattern starts with [!]. *)
  | Range  (** The pattern holds a [[...]] character range. *)
  | No_path  (** The pattern is only slashes. *)
  | Dangling_escape  (** The line ends with a lone backslash. *)
  | Bad_owner of Owner.error

(** A line GitHub skips: its 1-based number, its text and why. *)
type problem = private { line : int; text : string; why : why }

(** The rules in file order and the skipped lines. *)
type t

val parse : string -> t
val rules : t -> rule list
val problems : t -> problem list
val explain : why -> string
val to_string : t -> string
val owners : t -> string -> rule option
