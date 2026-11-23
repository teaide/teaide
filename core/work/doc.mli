(** A doc of the organization's workspace: Markdown under [docs/], whose fences such as [```widget Hotspots] draw that
    widget in place, live. Front matter between [---] lines may name its title and the page it was imported from. *)

type t = private {
  path : string;  (** Relative to the docs folder. *)
  title : string;
  origin : Event.origin option;
  body : string;  (** The Markdown after the front matter. *)
}

val of_markdown : path:string -> string -> t
val front : title:string -> origin:Event.origin -> string
