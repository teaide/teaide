(** What a person or an agent does in a room, as a call of the [room] integration says it. *)

(** What an agent does in its room. *)
type role = Builder | Answerer | Reviewer | Tester

val role : Protocol.room_role -> role
val as_room : role -> Protocol.room_role

type saying = { thread : string option; receiver : string; text : string }
type reading = { thread : string option; from : int option; count : int option }
type planning = { thread : string option; title : string }
type retitling = { thread : string option; task : int; title : string }
type claiming = { thread : string option; task : int; holds : string list option; lease : int option }
type giving = { thread : string option; task : int; agent : string; lease : int option }
type casting = { thread : string option; agent : string; roles : role list }
type narrowing = { thread : string option; agent : string; allowed : role list option  (** Every role its owner gives, when left out. *) }

type t =
  | Say of saying
  | Read of reading
  | Plan of planning
  | Retitle of retitling
  | Claim of claiming
  | Give of giving
  | Roles of casting
  | Narrow of narrowing

(** The chat whose room is meant; an agent's call leaves it out. *)
val thread : t -> string option

val offers : t Integration.Offer.t list

type delivered = { delivered : string  (** The agent that heard it. *) }
type tasked = { task : int; lease : int option  (** The lease it is held by now. *) }
type cast = { roles : role list }
type narrowed = { agent : string }
type line = { number : int; line : string }
type lines = { total : int; messages : line list }

(** What a call did, or the lines it read. *)
type answer = Delivered of delivered | Tasked of tasked | Cast of cast | Narrowed of narrowed | Lines of lines

val answer_to_json : answer -> Yojson.Basic.t
