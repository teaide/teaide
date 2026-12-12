(** What a chat line is about, typed (board K, the Chat API): the subjects a chat exposes to the widgets that claim
    them. A line's subject comes from the records the chat already keeps: a read, an edited file, a command run, a
    link in a reply. *)

val kind : Protocol.chat_subject -> Protocol.subject_kind
val kinds : Protocol.subject_kind list
val kind_of_string : string -> Protocol.subject_kind option
val kind_to_string : Protocol.subject_kind -> string

(** The subjects one entry of a thread shows, in order: its checkout's path and the files the chat changed, as the
    chat's changes tell them. *)
val of_entry : checkout:string -> changes:Protocol.chat_change list -> Protocol.chat_entry -> Protocol.chat_subject list

(** The web addresses in a text, in order, each once. *)
val links : string -> string list
