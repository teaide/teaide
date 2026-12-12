(** Whether the person looks at a chat's edits on disk file by file or trusts them (board H4 v4): the chat's own
    choice (its log), then the person's choice for every chat (["edits_trust": "all_chats"] in their [agents.json]),
    then a question. Edits that wait for the person ([Ask_before_changes]) are always looked at file by file. *)

(** A chat's own choice. *)
type chat = Reviews_each | Trusts_chat

(** The person's choice for every chat, kept across projects and restarts. *)
type person = Asks | Trusts_all

(** Why the person's choice was not kept: their [agents.json] could not be read as an object or written. *)
type error = Unwritable of { path : string; report : string }

val of_events : Protocol.session_ref -> Protocol.event list -> chat option
val person : config:string -> person
val trust_all : config:string -> (unit, [> `Oversight of error ]) result
val review : Settings.edits -> chat option -> person -> Protocol.edits_review
