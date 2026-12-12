(** What a widget with access to chats is told (board K, level 2): whether the person is in a chat and for how long,
    and the newest turn's start or end. The words of a turn reach only a widget that holds the separate right to read
    them: {!fed} is the one way the core turns activity into what a widget gets. *)

(** What a widget listens to. *)
type listen = Chat_active | Turn_started | Turn_finished

(** Whether a widget may read the words of the chats it listens to. *)
type reading = Blind | Words

type phase = Started | Finished

(** A turn of a chat, numbered by its event, with the person's words that started it or the reply that ended it. *)
type turn = { number : int; chat : Protocol.session_ref; phase : phase; words : string }

type t = { chat : Protocol.session_ref option; minutes : int; turn : turn option }

val listens : listen list
val listen_of_string : string -> listen option
val listen_to_string : listen -> string

(** The chat's key a widget sees, such as [goal:g1] or [thread:c4]. *)
val key : Protocol.session_ref -> string

(** The newest turn the log tells of. *)
val newest : Protocol.event list -> turn option

(** What a widget that listens to these, reading this way, gets of the activity. *)
val fed : reading -> listen list -> t -> Yojson.Safe.t
