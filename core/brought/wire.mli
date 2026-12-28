(** What a room link carries between the room owner's core and the core on the device of the person who brings her
    agent: up from her device, down from the room. Her login never travels: nothing up has a place for it, and
    every message up is sealed only through [Outbound], which refuses one that carries a secret her device knows. *)

(** What the room asks the agent's owner herself, on her device. *)
type about =
  | Running of { command : string }  (** Her agent would run this command in its lane. *)
  | Request of { from : string; text : string }  (** Someone else in the room asks her agent this. *)

(** Her answer; [Always] lets the same again without asking. *)
type answer = Yes | No | Always

type up =
  | Offer of { device : string; author : string; email : string; offers : Protocol.agent_offer list }
      (** The runtimes on her device, signed in or not, the names of her skills, and whom her commits are by. *)
  | Brought of { runtime : Protocol.brought_runtime; model : string; terms : Protocol.brought_terms; shared : string list  (** Her skills named in the room, when her terms share them. *) }
  | Not_brought of { why : string }
  | Mcp of { call : int; message : Derived.Foreign.t }  (** One JSON-RPC message of her runtime to TeaIDE's MCP server, unread. *)
  | Replied of { turn : int; text : string }
  | Turn_failed of { turn : int; why : string }
  | Spent of { tokens : int; cost : float option }
  | Paused of Protocol.brought_state
  | Taken_back
  | Owner_answered of { ask : int; answer : answer }

type down =
  | Welcome of { owner : string; room : string }
  | Bring_asked of { runtime : Protocol.brought_runtime; terms : Protocol.brought_terms }
  | Granted of { agent : string; lane : string }
  | Turn of { turn : int; text : string }
  | Turn_over of { turn : int }  (** The room waits for that turn no more. *)
  | Mcp_answer of { call : int; answer : Derived.Foreign.t option }  (** The server's answer to that message; none to a notification. *)
  | Pause_asked of Protocol.brought_state
  | Take_back_asked
  | Stopped of { why : string }
  | Owner_asked of { ask : int; about : about }
  | Ask_over of { ask : int }  (** That question is settled, on her page or because nobody waits for it. *)

val up_to_json : up -> Yojson.Basic.t
val up_of_json : Yojson.Basic.t -> up
val down_to_json : down -> Yojson.Basic.t
val down_of_json : Yojson.Basic.t -> down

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
