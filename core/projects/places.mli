(** Every chat's place on this machine and the worktrees TeaIDE made: [<data>/chats/places.jsonl], latest line wins. *)

(** A chat, by its project's key and its session there. *)
type chat = { project : string; session : Protocol.session_ref }

(** A new chat's first message: its words and the files that came with them. *)
type message = { text : string; attachments : Protocol.chat_attachment list }

(** Held words and the thread's turn that already says them, when the chat said them before it moved. *)
type held = { message : message; said : string option; groom_with : Protocol.configured_model option  (** The model to think the words through with first. *) }

(** Words that waited behind the chat's turn when it moved, and who sent them. *)
type queued = { by : Protocol.steerer; message : message }

type entry =
  | Checked_out of { chat : chat; path : string }  (** The chat's next turns run in this checkout. *)
  | Filed of { chat : chat; filing : Protocol.chat_filing }
  | Made of Ownership.made
  | Retired of { path : string }  (** A worktree TeaIDE made is gone. *)
  | Held of { chat : chat; text : string; attachments : Protocol.chat_attachment list; said : string option; groom_with : Protocol.configured_model option }
      (** Words sent where the chat is filed: a new chat's first message, or the one its move took along. *)
  | Released of { chat : chat }  (** The held message was sent. *)
  | Queued of { chat : chat; by : Protocol.steerer; text : string; attachments : Protocol.chat_attachment list }
      (** Words queued behind the chat's turn when it moved, for the core it moved to. *)
  | Unqueued of { chat : chat }  (** The oldest of those words left this place: into its core's queue, or on with the chat. *)
  | Deleted of { chat : chat }  (** The person deleted the chat, or hid one someone else started. *)

type t

type error = Unwritable of { path : string; report : string }

(** Whether a chat still has a row: a deleted thread is gone from every project it was in, a goal from its own. *)
type presence = Present | Gone

val empty : t
val add : t -> entry -> t
val read : home:string -> t
val append : home:string -> entry -> (unit, [> `Places of error ]) result
val checkout : t -> chat -> string option
val runs_in : t -> chat -> standing:Checkout.t -> Checkout.t list -> Checkout.t
val filing : t -> chat -> Protocol.chat_filing option
val presence : t -> chat -> presence
val owner : t -> string -> Ownership.owner
val held : t -> chat -> held option
val returnable : t -> chat -> string option
val chats_in : t -> at:(string -> bool) -> chat list

val moved : t -> chat -> into:string -> Protocol.chat_filing -> held option -> queued list -> entry list
val waiting : t -> project:string -> (chat * held) list
val queued : t -> project:string -> (chat * queued) list
val entry_to_json : entry -> Yojson.Basic.t
val entry_of_json : Yojson.Basic.t -> entry
