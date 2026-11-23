(** A board as its events tell it: its title, its columns, and each card's column, every one held by its latest writer. *)

type t = private {
  id : Chat.Ulid.t;
  title : string;
  columns : string list;
  cards : (Chat.Ulid.t * string) list;  (** Each issue on the board and its column, ordered by issue id. *)
  origin : Event.origin option;
}

val of_events : Event.t list -> t option
