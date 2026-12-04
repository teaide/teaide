(** A screenshot an agent or the person took: its id, the viewport it was taken at, where its PNG is kept, and the
    marker that shows it to a model. *)

(** A shot's id: lowercase letters, digits and hyphens, at most 64 characters, such as [sh41-1440x900]. *)
module Id : sig
  type t

  val of_string : string -> t option
  val to_string : t -> string
end

(** A viewport: 200 to 4096 pixels each way. *)
module Viewport : sig
  type t = private { width : int; height : int }

  val make : width:int -> height:int -> t option
  val of_string : string -> t option
  val to_string : t -> string
end

val id : seq:int -> Viewport.t -> Id.t
val folder : string list
val path : project:string -> Id.t -> string

(** A part of a message: words, or a shot to show. *)
type piece = Words of string | Shown of Id.t

val marker : Id.t -> string
val pieces : string -> piece list
