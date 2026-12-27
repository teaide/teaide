(** What an "Always" on a shell command's consent card binds to (docs/decisions.md, D112 amended 2026-12-14): the
    read-only programs the command runs, in this project with any arguments, or else that exact command. *)

(** A program TeaIDE knows only reads, with the arguments it was given: [cat], [grep], [git log]. *)
module Program : sig
  type t

  val to_string : t -> string
end

(** A command in the plain shell this reading follows: simple commands of words, assignments and redirects, joined
    by [|], [;], [&&], [||] and newlines. Expansions, substitutions, subshells, braces, here-documents, comments and
    reserved words are outside it. *)
module Command : sig
  type t

  val parse : string -> t option

  (** The command in one canonical spelling, which {!parse} reads back to the same command. *)
  val to_string : t -> string
end

type t = private
  | Programs of Program.t * Program.t list  (** Every program only reads and nothing is written: Always binds to them. *)
  | Exact of string  (** Anything else: Always binds to this command, spelled canonically when {!Command} reads it. *)

val of_command : string -> t

(** The binding of a call that standing grants of this project answer, if they do. *)
val covered : granted:t list -> t -> t option

(** A command that works on GitHub with [gh], signed in as the person, outside the project's sandbox. *)
module Github : sig
  type t =
    | Reads  (** It only reads GitHub, and touches nothing on this computer but what gh printed. *)
    | May_change  (** It works on GitHub, and is not known to only read. *)

  (** [None] for a line that does anything else too, or that {!Command} does not read. *)
  val of_command : string -> t option
end
