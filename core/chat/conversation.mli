(** One conversation as its events tell it, whatever order they arrived in: the turns ordered by stamp and id, and
    each register (title, pin, shelf, visibility) held by its latest writer, ties broken by author key, then id. *)

(** A turn as the conversation shows it. *)
type turn = { id : Ulid.t; stamp : Stamp.t; author : Author.t; turn : Event.turn; quoted : Ulid.t option }

(** Whether the conversation is still shown here. *)
type fate =
  | Live
  | Deleted  (** Its starter wrote a tombstone. *)
  | Hidden  (** Someone hid it on this checkout. *)

type fork = { source : Ulid.t; through : Ulid.t }

(** Where the conversation started: the project's identity and the worktree. *)
type origin = { project : Ulid.t; place : Event.place }

type t = private {
  id : Ulid.t;
  title : string;  (** The latest title written, else the first thing said, cut to 80 bytes. *)
  starter : Author.t;
  started : Stamp.t;
  updated : Stamp.t;
  turns : turn list;
  authors : Author.t list;  (** Everyone who wrote a turn, in the order they first did. *)
  pin : Event.pin;
  shelf : Event.shelf;
  visibility : Event.visibility;
  fate : fate;
  fork : fork option;
  origin : origin option;  (** None for a conversation from before origins were written. *)
  linked : Event.place list;  (** The worktrees goals started from it work in, in the order they were linked. *)
  native : Native_session.next;  (** How its next turn meets a runtime that keeps sessions, as the latest binding says. *)
  answered_in : (Ulid.t * Native_session.place) list;  (** Each turn answered in a runtime's session, by its reply, in order. *)
}

val of_events : Event.t -> Event.t list -> t
