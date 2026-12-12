(** What a widget with access to chats is told (board K, level 2); words only through {!fed}. *)

(** What a widget listens to. *)
type listen = Chat_active | Turn_started | Turn_finished

(** Whether a widget may read the words of the chats it listens to. *)
type reading = Blind | Words

type phase = Started | Finished

(** A chat turn, numbered by its event, with its words. *)
type turn = { number : int; chat : Protocol.session_ref; phase : phase; words : string }

type t = { chat : Protocol.session_ref option; minutes : int; turn : turn option }

val listens : listen list
val listen_of_string : string -> listen option
val listen_to_string : listen -> string

val key : Protocol.session_ref -> string

val newest : Protocol.event list -> turn option

val fed : reading -> listen list -> t -> Yojson.Safe.t
