(** Everything behind [/collab/]: Yjs documents over y-websocket, and the people feed. *)

type t

(** How the owner set the session up. *)
type settings = {
  owner : Person.Name.t;  (** The owner's display name. *)
  remote : Origin.t option;  (** An HTTPS tunnel's origin that browsers may also come from. *)
}

(** The parts of an HTTP request the relay reads. *)
type request = { path : string; query : (string * string) list; headers : (string * string) list }

val create : log:Log.t -> session:Protocol.session_id -> dir:string -> settings -> t

val own : t -> string -> unit
val origin : t -> local:string -> string -> string option
val person : t -> string -> Person.t option
val owner : t -> Person.t
val remote : t -> Origin.t option

val serve :
  t -> local:string -> ?vouched:Person.t -> request -> Lwt_io.input_channel -> Lwt_io.output_channel -> unit Lwt.t
(** [vouched] is who the server already admitted by other means than a token (the owner, for a paired device). *)
