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
