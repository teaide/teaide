(** Her device while it serves a room's link: which of her agents is in the room, the turns it works on, what those turns
    ask of the room, and what the room asks her. All of it ends with the link. *)

(** A turn of hers: the lane it works in, its words, and what carries a message of the runtime to TeaIDE's MCP server in the
    room. It is cancelled once the room wants it no more. *)
type turn = { lane : string; text : string; relay : Json_rpc.t -> Json_rpc.t option Lwt.t }

type thought = { reply : string; tokens : int; cost : float option }

(** One of her agents, as it answers under the terms she brought it on. *)
type agent = {
  name : string;
  label : string;  (** Its model, as the room says it. *)
  skills : string list;  (** The names of the skills it uses. *)
  backing : Backing.t;
  think : turn -> (thought, string) result Lwt.t;
}

type device = {
  offer : Brought.Wire.up;
  secrets : Brought.Wire.Secrets.t;
  agent : Protocol.brought_runtime -> Protocol.brought_terms -> agent option;  (** None for a runtime that is not set up. *)
  answers : Brought.Wire.about -> Brought.Wire.answer Lwt.t;  (** One question at a time; cancelled once it is answered in the room. *)
  say : string -> unit;
}

(** Serves the link until it closes, and leaves nothing working after it. *)
val served : device -> Link.t -> unit Lwt.t
