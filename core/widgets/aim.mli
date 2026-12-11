(** What a widget ask makes, read from its words with no model (D109): a new widget, a change of one of the person's
    kept widgets, or, when a kept widget is open and the words neither ask for a new one nor say how to change it, a
    question for the model. Words that ask for a widget ("make a widget that…", "сделай виджет…") make a new one. A kept
    widget is changed when the words name it, point at it ("it", "это"), continue the chat that made it, or ask a
    change while the person has it open. *)

(** Why the words make a new widget. *)
type fresh =
  | Opening  (** They are the goal's own ask. *)
  | Asks_new  (** They ask for a widget ("make a widget that…", "сделай виджет…", "another widget"). *)
  | Names_none  (** They name none of the person's widgets, point at none, and none is open. *)

(** Why the words change a kept widget. *)
type because =
  | Named  (** They name it. *)
  | Pointed  (** They point at it: the widget of the conversation, else the one open. *)
  | In_chat  (** It is the kept widget this chat last made. *)
  | Opened  (** They ask a change, and the person has it open. *)

type t =
  | Fresh of fresh
  | Change of { widget : Layer.Name.t; because : because }
  | Unsure of Layer.Name.t  (** It is open, and only the model can tell whether the words change it. *)

(** What the words can reach: the widgets the layer keeps, the one the conversation made, and the ones the person has
    open, the one in focus first. *)
type reach = { kept : Layer.Name.t list; made : Layer.Name.t option; opened : Layer.Name.t list }

val read : reach -> string -> t

(** One line for the journal and the agent's step: "A new widget: the words name none of your widgets". *)
val line : t -> string
