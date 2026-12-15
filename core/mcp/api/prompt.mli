(** The recipes an agent can ask for ([prompts/list], [prompts/get]): build a widget, listen to a room, ask a person and
    wait, share access to an agent. Each names the real tools it uses. *)

(** An argument a recipe takes, and whether it must be given. *)
type argument = { key : string; about : string; need : need }

and need = Required | Optional

type t = private { name : string; about : string; arguments : argument list; text : (string * string) list -> string }

val all : t list
val named : string -> t option

(** The recipe as [prompts/list] answers it. *)
val listed : t -> Yojson.Basic.t

(** The recipe as [prompts/get] answers it, with these arguments. *)
val got : t -> (string * string) list -> Yojson.Basic.t
