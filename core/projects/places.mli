(** Every chat's place on this machine and the worktrees TeaIDE made: [<data>/chats/places.jsonl], latest line wins. *)

(** A chat, by its project's key and its session there. *)
type chat = { project : string; session : Protocol.session_ref }

(** A new chat's first message: its words and the files that came with them. *)
type message = { text : string; attachments : Protocol.chat_attachment list }

type entry =
  | Checked_out of { chat : chat; path : string }  (** The chat's next turns run in this checkout. *)
  | Filed of { chat : chat; filing : Protocol.chat_filing }
  | Made of Ownership.made
  | Retired of { path : string }  (** A worktree TeaIDE made is gone. *)
  | Held of { chat : chat; message : message }  (** A new chat's first message, sent where the chat is filed. *)
  | Released of { chat : chat }  (** The held message was sent. *)

type t

type error = Unwritable of { path : string; report : string }

val empty : t
val add : t -> entry -> t
val read : home:string -> t
val append : home:string -> entry -> (unit, [> `Places of error ]) result
val checkout : t -> chat -> string option
val runs_in : t -> chat -> standing:Checkout.t -> Checkout.t list -> Checkout.t
val filing : t -> chat -> Protocol.chat_filing option
val owner : t -> string -> Ownership.owner
val held : t -> chat -> message option
val returnable : t -> chat -> string option

(** What a move of [chat] into the project keyed [into] notes: the message it goes on with there, how it arrived, and
    that it left. *)
val moved : chat -> into:string -> Protocol.chat_filing -> message option -> entry list
val waiting : t -> project:string -> (chat * message) list
val entry_to_json : entry -> Yojson.Safe.t
val entry_of_json : Yojson.Safe.t -> entry option
