(** An issue as its events tell it: every register held by its latest writer, links and comments as they grew. *)

type link = { relation : Event.relation; direction : Event.direction; target : Event.target }
type comment = { author : Chat.Author.t; text : string; stamp : Chat.Stamp.t }

type t = private {
  id : Chat.Ulid.t;
  title : string;
  body : string;
  status : Event.status;
  assignee : string option;
  labels : string list;
  links : link list;  (** In event order, each once. *)
  comments : comment list;  (** In event order. *)
  origin : Event.origin option;
  created : Chat.Stamp.t;
  updated : Chat.Stamp.t;
}

val of_events : Event.t list -> t option
val handle : t -> string
