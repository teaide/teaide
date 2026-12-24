(** Runs grooms ([Groom]): both models draft at once, the first settles the drafts, then the task is written once the
    person has answered. Every step is a [groom.changed] event; a stop, or a restart of the core, ends the step under way. *)

type t

val create : Log.t -> session:Protocol.session_id -> project:string -> agents:Agents.t -> t

(** What the seats read besides the words: the chat so far and what came with the message. *)
type given = { where : Agents.where; recalled : string; context : Assist.Context.resolved list }

(** Which two models think: the chat's own and its partner, none when either has no model. *)
type table = private { first : Model.agent; second : Model.agent; partner : Protocol.configured_model }

val seated : t -> Protocol.session_ref -> Protocol.configured_model -> (table, Protocol.problem) result

(** The partner a call names, or the first other model the project set up; the chat's own again when it has no other. *)
val partner : t -> Protocol.session_ref -> string option -> (table, string) result

val offered : t -> table -> conversation:Protocol.conversation_id -> turn:string -> string -> unit
val begun : t -> table -> given -> conversation:Protocol.conversation_id -> turn:string -> string -> unit

(** The chat's latest groom. *)
val latest : t -> Protocol.conversation_id -> Protocol.groom option

val found : t -> Protocol.conversation_id -> Protocol.groom_id -> (Protocol.groom, Protocol.problem) result

(** What a step leaves for the chat: nothing, or a message of the person's that its agent answers, told more than is shown. *)
type next = Settled | Says of { said : string; told : string; sent : unit -> unit }

val stepped : t -> given -> Protocol.groom -> Protocol.groom_step -> (next, Protocol.problem) result

(** The person's own words to the questions a groom asks; none when it asks nothing. *)
val answered : t -> given -> Protocol.conversation_id -> after:string -> string -> unit option

(** What the agent must know of a written task the person has not started, with their next words. *)
val pending : t -> Protocol.conversation_id -> string option
