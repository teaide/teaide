(** Every goal and Ask thread as one chat (docs/home.md, Chats): one notion of where a chat stands for both, its link
    to the decisions its agents wait on, and what its thread shows. A goal started from an Ask thread belongs to that
    thread, and any other goal is a chat of its own, so each goal, and each decision it waits on, shows in one chat. *)

type t

(** Folds every thread of the ledger: an archived, deleted or hidden one has no row, and neither have its goals. *)
val of_events : Protocol.event list -> Chat.Conversation.t list -> t
val rows : t -> Protocol.chat_row list

(** Where a picked thread's later words go (docs/home.md, Chats). *)
type destination =
  | Steer of Protocol.goal_id  (** The thread's work that is still going: the words go to it. *)
  | Answer  (** Nothing going: one model turn reads them, answers, and starts work or moves the chat when it chooses. *)

val destination : t -> Protocol.conversation_id -> destination
(** What still runs in a chat. *)
type working = Goal of Protocol.goal_id | Question of Protocol.question_id

val working : t -> Protocol.session_ref -> working list

(** Everything that still runs, in chats that are listed and in those that are not. *)
val going : t -> working list
val continued : t -> Protocol.conversation_id -> Protocol.goal_id option

val shown : t -> Protocol.session_ref -> Protocol.chat_thread option
val rounds : string list -> (string * int) list

(** One line of a thread's ended goals that a move carries into the project the chat goes to. *)
type told =
  | Told_words of string
  | Told_said of Chat.Ulid.t  (** Words the thread already holds, as the turn that said them. *)
  | Told_acted of Protocol.chat_action
  | Told_answer of string

val told : t -> Protocol.conversation_id -> told list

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

  val raising : by:Protocol.steerer -> int -> message list -> Protocol.body list option

  val removing : by:Protocol.steerer -> int -> message list -> Protocol.body list option
end
