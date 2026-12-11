(** Where the model files a new chat by its first message, read from its one JSON block. *)

type t =
  | General
  | Project of string  (** A project's name or folder, as the model gave it. *)
  | Clone of string  (** The repository's URL. *)

(** Why an answer is no filing. *)
type refusal =
  | Unfenced  (** No JSON block. *)
  | Unreadable of string
  | Missing of string  (** A field it must have. *)
  | Unknown_target of string

val read : string -> (t, [> `Filing of refusal ]) result
val instructions : (string * string) list -> string
val clone_folder : projects:string -> string -> string
val projects_folder : unit -> string
val landing : general:string -> Protocol.filing_decision -> string
