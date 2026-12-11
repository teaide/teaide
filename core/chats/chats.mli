(** Every goal and Ask thread as one chat (docs/home.md, Chats): one notion of where a chat stands for both, its link
    to the decisions its agents wait on, and what its thread shows. A goal started from an Ask thread belongs to that
    thread, and any other goal is a chat of its own, so each goal, and each decision it waits on, shows in one chat. *)

type t

val of_events : Protocol.event list -> Chat.Conversation.t list -> t
val rows : t -> Protocol.chat_row list
val thread_goal : t -> Protocol.conversation_id -> Protocol.goal_id option
val shown : t -> Protocol.session_ref -> Protocol.chat_thread option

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
