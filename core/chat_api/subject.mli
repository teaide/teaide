(** What a chat line is about, typed (board K, the Chat API). *)

val kind : Protocol.chat_subject -> Protocol.subject_kind
val kinds : Protocol.subject_kind list
val kind_of_string : string -> Protocol.subject_kind option
val kind_to_string : Protocol.subject_kind -> string

val fields : Protocol.subject_kind -> (string * string) list
val line : Protocol.subject_kind -> string

val of_entry : checkout:string -> changes:Protocol.chat_change list -> Protocol.chat_entry -> Protocol.chat_subject list

val links : string -> string list
