(** Everything behind [/collab/]: Yjs documents over y-websocket, and the people feed. *)

type t

(** How the owner set the session up. *)
type settings = {
  owner : Person.Name.t;  (** The owner's display name. *)
  remote : Origin.t option;  (** An HTTPS tunnel's origin that browsers may also come from. *)
}

(** Where the feed hands conversation commands, with the person who sent them, and hears of conversation events:
    [recorded n] waits for events past the [n]th and answers the new count with them as replies. *)
type conversations = {
  command : Person.t -> Protocol.command -> (Protocol.reply option, Protocol.problem) result Lwt.t;
  recorded : int -> (int * Protocol.reply list) Lwt.t;
}

(** How much of the session a door opens: all of it, or the one chat a guest is held to. *)
type reach =
  | Whole
  | Held of {
      sight : unit -> Protocol.event -> Protocol.event option;  (** A fresh fold of the log from its start: what of each event reaches them. *)
      replies : Protocol.reply -> Protocol.reply option;  (** What of a conversation's reply reaches them. *)
      opens : Doc.t -> (Room.hand, Protocol.problem) result;  (** Whether a document opens to them, and for reading or writing. *)
      lens : Yojson.Safe.t -> Yojson.Safe.t option;  (** What of another person's presence they see. *)
    }

(** What the person behind a feed may do, from the organization's roster: [may] checks a command against their role,
    [invite] mints a link with a role and a lifetime in hours, [revoke] ends an invite by its id, [admitted] tells
    the feed who they are in the organization, [reach] how much of the session they get. Without a door the owner alone invites, as a guest with the owner's
    rights. *)
type door = {
  may : Protocol.command -> (unit, Protocol.problem) result;
  invite :
    name:Person.Name.t -> role:Protocol.team_role option -> hours:int option -> scope:Protocol.invite_scope option -> audience:Protocol.invite_audience option -> (Protocol.reply, Protocol.problem) result;
  revoke : string -> (unit, Protocol.problem) result;
  admitted : Protocol.reply;
  reach : reach;
  drawn : Yojson.Safe.t -> Yojson.Safe.t;  (** Every frame of the feed as they may read it: a guest never gets a secret. *)
  hides : Doc.t -> (Doc.t, Protocol.problem) result;  (** The document, unless it is a file they may not open. *)
}

(** The parts of an HTTP request the relay reads. *)
type request = { path : string; query : (string * string) list; headers : (string * string) list }

val create :
  log:Log.t -> session:Protocol.session_id -> dir:string -> ?conversations:conversations -> ?present:(Room.presence list -> unit) -> settings -> t
val owner : t -> Person.t

val own : t -> string -> unit
val origin : t -> local:string -> string -> string option
val person : t -> string -> Person.t option

(** The session's person of this name, enlisted as a guest when new: how a member of the roster shows in presence,
    comments and layouts. *)
val welcome : t -> Person.Name.t -> Person.t
val remote : t -> Origin.t option

(** Who is in the session's presence room now, and who types in which chat; nobody while no page is open. *)
val here : t -> Room.presence list * (Person.t * string) list

(** Tells the session's presence room this person types in a chat now, or stopped; nothing while no page is open. *)
val typed : t -> Person.t -> string option -> unit

val serve :
  t -> local:string -> ?vouched:Person.t -> ?door:door -> request -> Lwt_io.input_channel -> Lwt_io.output_channel -> unit Lwt.t
