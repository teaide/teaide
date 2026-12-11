(** Every goal and Ask thread as one chat (docs/home.md, Chats): one notion of where a chat stands for both, its link
    to the decisions its agents wait on, and what its thread shows. A goal started from an Ask thread belongs to that
    thread, and any other goal is a chat of its own, so each goal, and each decision it waits on, shows in one chat. *)

type t

val of_events : Protocol.event list -> Chat.Conversation.t list -> t
val rows : t -> Protocol.chat_row list

(** Where a picked thread's later words go (docs/home.md, Chats). *)
type destination = Navigation  (** They open a project: a turn of its own, never a follow-up. *) | Within of within

(** Where words that stay in the thread go. *)
and within =
  | Follow_up of Protocol.goal_id  (** The thread's last work that is not a navigation, unless the person stopped it. *)
  | Answer  (** A question with nothing to follow up: the thread answers it. *)
  | Fresh  (** Work with nothing to follow up: a new goal the thread owns. *)

val destination : t -> Protocol.conversation_id -> delivery:Protocol.chat_delivery option -> Sessions.Words.t -> string -> destination
val shown : t -> Protocol.session_ref -> Protocol.chat_thread option

(** What a thread's ended goals said, oldest first: the person's words and the last answer, the words a move carries. *)
val told : t -> Protocol.conversation_id -> (string * string option) list

(** The thread a goal belongs to and the folder it opened, when that goal opened a project as a fresh chat's only turn. *)
val opened : t -> Protocol.goal_id -> (Protocol.conversation_id * string) option

module Delivery : sig
  type phase = Pending | Dispatching | Failed of { at : float; reason : string }
  type message = {
    number : int;
    chat : Protocol.session_ref;
    by : Protocol.steerer;
    text : string;
    attachments : Protocol.chat_attachment list;
    phase : phase;
  }

  val of_events : Protocol.event list -> message list
end
