(** What a person asks of their arrangement of the workspace in words, as a model read it into typed operations, and
    what those come to on the person's sheets: a view placed in a dock, a dock shown or hidden, a layout switched to, the
    current layout saved under a name of the person's, a named layout deleted, the layouts listed, another workspace pack.
    A named layout is a pick of the sheet [""] ([named:<name>] to the layout it was made from, [""] once deleted) and a
    sheet of its own; the layout shown is the pick [layout], the workspace pack the pick [workspace]. *)

(** Why an answer is no arrangement. *)
type refusal = Unfenced | Unreadable of string | Malformed of string

(** What the model answered: one line for the person, and the operations in order. *)
type t = { said : string; ops : Protocol.arrangement_op list }

val read : string -> (t, refusal) result
val explained : refusal -> string
val current : Arrangement.sheets -> string option
val named : Arrangement.sheets -> (string * string) list
val changes : Arrangement.sheets -> fallback:string -> Protocol.arrangement_op list -> (string * Protocol.layout_change list) list
