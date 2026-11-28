(** Panels summoned and dismissed by name, with no model: the catalogue of what the workspace can show (the pack's views
    and the person's widgets, each under the names a person calls it by, in English and Russian, and the dock it lives
    in), and the short sentences that name one ("show tests", "open source control", "activate the Sentry panel", "hide
    it", "put it on the left") read into arrangement operations; a name's first word is enough when no other name starts
    with it ("the Sentry panel" for SentryIssues). Anything longer or unknown is left to the model. *)

(** A panel the workspace can show: its view, the names it answers to, lowercase, and the dock it comes in. *)
type entry = private { view : string; names : string list; dock : Protocol.dock_side }

(** What a sentence came to: what to tell the person, and the operations. *)
type summoned = { said : string; ops : Protocol.arrangement_op list }

val catalogue : widgets:string list -> entry list
val read : entry list -> last:string option -> string -> summoned option
