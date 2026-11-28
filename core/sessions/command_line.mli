(** A terminal command an agent may run without a consent card: words with plain or quoted text only, so the shell
    that runs it reads exactly these words. No shell metacharacter ([; & | < > $ ` \ ( ) { } [ ] * ? ~ ! #] or a line
    break), no empty command, no argument that leaves the folder (absolute, or with a [..] part). *)

type t

type error =
  | Empty
  | Metacharacter of char
  | Unterminated_quote
  | Leaves_folder of string  (** An absolute argument or one with a [..] part. *)

val parse : string -> (t, [> `Command_line of error ]) result
val words : t -> string list

(** The first allowed command whose words begin this command's words, word for word. *)
val allowed_by : t list -> t -> t option

val to_string : t -> string
