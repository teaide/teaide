(** Widgets written by a model from a person's words: the model writes Dartea, the core builds it,
    and build errors go back to the model until the widget runs. *)

val ask : Log.t -> project:string -> skills:Skills.Catalog.roots -> reply:(Protocol.reply -> unit Lwt.t) -> string -> unit Lwt.t
val wish : string -> string option
