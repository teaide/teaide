(** What a room link carries between the room owner's core and the core on the device of the person who brings her
    agent: up from her device, down from the room. Her login never travels: nothing up has a place for it, and
    every message up is sealed only through [Outbound], which refuses one that carries a secret her device knows. *)

type up =
  | Offer of { device : string; author : string; email : string; offers : Protocol.agent_offer list }
      (** The runtimes on her device, signed in or not, the names of her skills, and whom her commits are by. *)
  | Brought of { runtime : Protocol.brought_runtime; model : string; terms : Protocol.brought_terms }
  | Not_brought of { why : string }
  | Call of { call : int; tool : string; arguments : Yojson.Safe.t }  (** An MCP [tools/call] of her runtime, unread. *)
  | Replied of { turn : int; text : string }
  | Turn_failed of { turn : int; why : string }
  | Spent of { tokens : int; cost : float option }
  | Paused of Protocol.brought_state
  | Taken_back

type down =
  | Welcome of { owner : string; room : string }
  | Bring_asked of { runtime : Protocol.brought_runtime; terms : Protocol.brought_terms }
  | Granted of { agent : string; lane : string; tools : Yojson.Safe.t list  (** As MCP's [tools/list] lists them. *) }
  | Turn of { turn : int; text : string }
  | Answered of { call : int; result : Yojson.Safe.t }
  | Failed of { call : int; error : Yojson.Safe.t }
  | Pause_asked of Protocol.brought_state
  | Take_back_asked
  | Stopped of { why : string }

val up_to_json : up -> Yojson.Safe.t
val up_of_json : Yojson.Safe.t -> up option
val down_to_json : down -> Yojson.Safe.t
val down_of_json : Yojson.Safe.t -> down option

(** The credentials her device holds: its runtimes' tokens and keys. Only ones of 8 characters or more count. *)
module Secrets : sig
  type t

  val of_list : string list -> t
end

(** A message up, encoded, that carries none of her device's secrets. *)
module Outbound : sig
  type t = private string

  type refusal = Carries_credential

  val of_up : Secrets.t -> up -> (t, [> `Wire of refusal ]) result
end
