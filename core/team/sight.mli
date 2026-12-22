(** Which logged events reach a socket. The owner and the owner's phones get them all; anyone else in the project never
    gets the owner's own devices (pairings and their revocations) nor the owner's own widgets; a guest held to one chat
    gets only what belongs to it. Every kind of event is classified by name: a kind added to the protocol does not
    compile until it is. *)

(** Something of a chat, by its id. *)
type id =
  | Goal of Protocol.goal_id
  | Agent of Protocol.agent_id
  | Diff of Protocol.diff_id
  | Decision of Protocol.decision_id  (** Also a run or a capability it asks for. *)
  | Consent of Protocol.consent_id
  | Question of Protocol.question_id
  | Thread of Protocol.comment_id  (** A comment, and the thread it starts. *)
  | Interjection of Protocol.interjection_id
  | Shot of Protocol.shot_id
  | Attachment of string  (** An attached file, by its name in the attachments folder. *)
  | Pin of int  (** A pin on the shared browser's page, by its number. *)
  | Widget of Protocol.widget_id  (** A widget made in the chat, and its live display. *)

(** What the log has shown so far of one chat a guest is held to: what belongs to it and the files it touched. *)
type held

val hold : Room.t -> held
val room : held -> Room.t

(** Whose a widget is: the owner's own sheet (Your devices, People with its fresh link), or one anyone in the project sees. *)
type whose = Owners | Anyones

(** Who reads the feed; a guest never hears of the owner's own widgets, of their asks, nor of any widget appearing in chats,
    and never of a widget's ask for its rights, which is the owner's. *)
type reader = Owner | Guest of (Protocol.widget_id -> whose) | Held of held

val shown : reader -> Protocol.event -> reader * Protocol.event option
(** What of the event reaches the reader, and the reader after it. *)

val seen : Room.t -> Protocol.event list -> held
(** The chat as these events, read in order, show it. *)

(** What only the owner settles: a widget's ask for its rights, and a widget's access to chats and place in the bar. *)
type owned = Rights_ask of Protocol.consent_id | Widget_app of string

val owners : Protocol.event list -> owned -> owned option
val holds : held -> id -> id option
val desk : Protocol.widget_id -> Protocol.widget_id option
val shows : held -> Protocol.widget_id -> Protocol.widget_id option

(** A file the held chat touched, read or written: evidence that its guest may read it. *)
module Touched : sig
  type t

  val path : t -> string
end

val touched : held -> string -> Touched.t option
val files : held -> Touched.t list
val title : held -> string option
val branch : held -> string option
