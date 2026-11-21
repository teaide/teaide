(** Ask conversations as the core runs them: a person asks or follows up, a read-only session answers with the
    earlier turns recalled, and every turn and setting is an event in the checkout's store. Shared conversations are
    published for git after redaction; sheets that arrive through git are imported. *)

type t

(** Which conversations a list shows. *)
type listing =
  | Current  (** Not archived; pinned ones first. *)
  | Pinned
  | Archived
  | Shared
  | All

(** A turn just posted, and the answer its read-only session will give. *)
type posted = {
  conversation : Protocol.conversation_id;
  turn : string;
  answer : (Agents.answered, Protocol.question_fault) result Lwt.t;
}

val create : Log.t -> project:string -> agents:Agents.t -> hub:Integration.Hub.t -> (t, [> `Store of Chat.Store.error | `Home of Chat.Home.error ]) result
val person : t -> Protocol.person_id -> name:string -> colour:string -> Chat.Author.t
val migrate : t -> asker:Chat.Author.t -> (int, Protocol.problem) result
val ask : t -> author:Chat.Author.t -> context:Yojson.Safe.t -> string -> (posted, Protocol.problem) result Lwt.t
val reply : t -> author:Chat.Author.t -> context:Yojson.Safe.t -> Protocol.conversation_id -> string -> (posted, Protocol.problem) result Lwt.t
val fork : t -> author:Chat.Author.t -> Protocol.conversation_id -> turn:string -> (Protocol.conversation_id, Protocol.problem) result
val set : t -> author:Chat.Author.t -> Protocol.conversation_id -> Protocol.conversation_setting -> (unit, Protocol.problem) result Lwt.t
val command : t -> author:Chat.Author.t -> Protocol.command -> (Protocol.reply option, Protocol.problem) result Lwt.t
val listed : t -> query:string option -> listing -> limit:int -> Yojson.Safe.t
val shown : t -> Protocol.conversation_id -> (Yojson.Safe.t, Protocol.problem) result
val cited : t -> commit:string -> Yojson.Safe.t Lwt.t
val exported : t -> Protocol.conversation_id -> (Yojson.Safe.t, Protocol.problem) result
val recall : t -> Protocol.conversation_id -> string option
val recorded : t -> int -> (int * Protocol.reply list) Lwt.t
val grown : t -> unit Lwt.t
val watch : t -> unit Lwt.t
