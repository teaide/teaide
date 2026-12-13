(** What an agent of a room reads of its chat in each turn (board L, When it joins): on its first turn a short digest
    of what came before, the whole chat, or nothing from before it joined; on every later turn what people and agents
    said since its last turn, tool noise left out. Never a message its owner cannot see. *)

(** Who said a message. *)
type speaker =
  | Person of string  (** A person, by name. *)
  | Agent of { key : string; name : string }  (** An agent of the room, by its key and the name people call it. *)
  | Chat_agent  (** The chat's own agent, before the chat was a room. *)
  | Room  (** The room's own record: a task given, a checkpoint merged. *)

(** A message of a chat: when, in which chat (its conversation's key), who said it, and the words. *)
type message = { at : float; chat : string; speaker : speaker; words : string }

(** How much of what came before its joining an agent's first turn reads. *)
type joining = Summary | Whole_chat | From_now

(** What an agent's owner may read: every chat, or only the chats she is held to. *)
type sight = Every_chat | Held_to of string list

(** One agent as it reads: its key, when it joined, when the last turn it took through began (none before), how it joins,
    and its owner's sight. *)
type reader = { key : string; joined : float; last : float option; joining : joining; sight : sight }

(** The most bytes a digest takes. *)
val bound : int

(** The messages the sight lets its reader see, in order. *)
val visible : sight -> message list -> message list

(** Who said what, newest kept, at most [bound] bytes. *)
val digest : message list -> string

(** What the reader's turn reads before the message it answers ([answering], left out), as lines for its briefing;
    empty when there is nothing to tell. *)
val caught : reader -> answering:string -> message list -> string

(** A message as one line: who said it and the words. *)
val line : message -> string
