(** The room owner's side of the agents people bring (board L). A guest's own core links to this one with her invite
    ({!Link}); an agent her offer says runs on her plan takes no requests from others, whatever her terms ({!Backing}); the room's rule and her rights and terms decide what her agent may do ({!Brought.Rights}); once brought
    it is a room agent in its own lane whose owner is she, its turns think on her device and every MCP message of
    its runtime is answered here by that lane's server, call by call, in her lane only. Running code asks whom the
    rights name, requests from others go to her by her terms, and what it spends counts against her cap. *)

type t

val create :
  Log.t ->
  session:Protocol.session_id ->
  rooms:Rooms.t ->
  agents:Agents.t ->
  door:Team.Door.t ->
  veil:Team.Veil.t ->
  chat:(Protocol.conversation_id -> unit -> (Rooms.chat, Protocol.problem) result Lwt.t) ->
  t

(** Serves one guest core's link until it closes; her agent pauses with it. *)
val linked : t -> Cloud.Tunnel.carrier -> unit Lwt.t

val offers : t -> by:Protocol.steerer -> Protocol.conversation_id -> Protocol.reply
val rule : t -> by:Protocol.steerer -> Protocol.conversation_id -> Protocol.room_agents -> (unit, Protocol.problem) result

val bring :
  t -> by:Protocol.steerer -> Protocol.conversation_id -> Protocol.brought_runtime -> Protocol.brought_terms -> (unit, Protocol.problem) result Lwt.t

(** Its owner or the room's owner pauses a brought agent, or lets it work again. *)
val pause : t -> by:Protocol.steerer -> Protocol.conversation_id -> agent:string -> Protocol.brought_state -> (unit, Protocol.problem) result Lwt.t

(** Its owner takes it back, or the room's owner removes it. *)
val remove : t -> by:Protocol.steerer -> Protocol.conversation_id -> agent:string -> (unit, Protocol.problem) result Lwt.t

(** Her answer, from her page, to what her own agent asks her; the first of her page and her terminal settles it. *)
val answered :
  t -> by:Protocol.steerer -> Protocol.conversation_id -> agent:string -> ask:int -> Protocol.owner_answer -> (unit, Protocol.problem) result
