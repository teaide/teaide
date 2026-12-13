(** One immutable event of a conversation, with an id no other machine mints. A conversation is the set of its
    events: turns only ever grow, and each piece of metadata is a register the latest writer holds. *)

(** What one turn of the conversation says. *)
type turn =
  | Said of { text : string; context : Protocol.context_item list }  (** A person asks or follows up. *)
  | Answered of { reply_to : Ulid.t; text : string; sources : Protocol.citation list; tokens : int }
  | Unanswered of { reply_to : Ulid.t; fault : Protocol.question_fault }
  | Moved of { into : string; kind : Protocol.project_kind; by : Protocol.chat_mover }  (** The chat went into the project named [into]. *)
  | Acted of Protocol.chat_action  (** A line of work done in the project the chat came from, carried by a move. *)

(** A worktree of the project, as a path relative to its main checkout (["."] for the checkout itself,
    [".teaide/worktrees/<name>"] for an agent's, never absolute), and the branch checked out there, if any. *)
type place = private { worktree : string; branch : string option }

type pin = Pinned | Unpinned
type shelf = Active | Archived
type visibility = Private | Shared

(** A chat's session in a runtime that keeps its own, as a turn left it. *)
type bound =
  | Answered_in of { place : Native_session.place; reply : Ulid.t }  (** The turn [reply] was answered in this session. *)
  | Fork_of of Native_session.place  (** A fork: its first turn forks this session in its runtime. *)

type change =
  | Turn of { turn : turn; quoted : Ulid.t option }  (** [quoted]: the turn of another conversation this one copies. *)
  | Forked of { source : Ulid.t; through : Ulid.t }  (** The conversation copies [source]'s turns up to [through]. *)
  | Titled of string
  | Pin of pin  (** This checkout's own; never published. *)
  | Shelf of shelf  (** This checkout's own; never published. *)
  | Visibility of visibility
  | Deleted  (** A tombstone; it counts only when the conversation's starter wrote it. *)
  | Hidden  (** Hidden on this checkout; never published. *)
  | Placed of { project : Ulid.t; place : place }  (** Where it started: the project's identity and the worktree; the earliest counts. *)
  | Linked of place  (** A worktree a goal started from it works in. *)
  | Bound of bound  (** This machine's own; never published. *)

type t = { id : Ulid.t; conversation : Ulid.t; stamp : Stamp.t; author : Author.t; change : change }

(** Whether an event leaves the checkout when its conversation is shared. *)
type reach = Published | Local

type refusal =
  | Not_object
  | Missing of string  (** A field that is absent or of another type. *)
  | Bad_id of { field : string; refusal : Ulid.refusal }
  | Bad_author of Author.refusal
  | Bad_part of { field : string; fault : Protocol.fault }
  | Bad_place of string  (** A worktree path that is empty or absolute. *)
  | Unknown_change of string
  | Bad_session  (** A runtime session that names no runtime, id or mark. *)

val place : worktree:string -> branch:string option -> (place, [> `Event of refusal ]) result
val compare : t -> t -> int
val reach : t -> reach
val to_json : t -> Yojson.Safe.t
val of_json : Yojson.Safe.t -> (t, [> `Event of refusal ]) result
