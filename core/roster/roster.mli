(** The [agents] integration: goals, agents, what waits for the person, and each one's timeline,
    as tools the core answers itself. The palette lists them, Auto draws them, widgets call them
    through the [Agents] module, and agents call them like any integration, a changing call
    through the consent card. The Ask thread tools write as [owner], the person who runs the core. *)

(** What the caller points the agents at, as it came. *)
module Pointers : sig
  type t = Pointers of Yojson.Basic.t
end

(** Follow up even when the words ask for another kind of work than the session's. *)
type keep = Here

(** What [agents.send] takes: the words, and the goal or the agent they go to. *)
type sending = { goal : string option; agent : string option; text : string; keep : keep option; context : Pointers.t option }

val sending_of_json : Yojson.Basic.t -> sending
val sending_to_json : sending -> Yojson.Basic.t

type place = Personal | Shared

(** What [agents.set] takes: a goal, and the settings to change. *)
type setting = {
  goal : string;
  model : string option;
  budget : int option;
  allow : string list option;
  tools : string list option;
  place : place option;
}

val setting_of_json : Yojson.Basic.t -> setting
val setting_to_json : setting -> Yojson.Basic.t

(** The schedules that will start a goal again, by id. *)
val recurring : Protocol.event list -> string list

val host :
  Log.t ->
  session:Protocol.session_id ->
  project:string ->
  skills:Skills.Catalog.roots ->
  Agents.t ->
  Converse.t ->
  owner:Chat.Author.t ->
  members:(unit -> Widgets.Host.member list) ->
  answers:(Protocol.steerer option -> Protocol.session_ref option -> (Backing.answering, Protocol.problem) result) ->
  Integration.Hub.t ->
  (unit, [> `Hub of Integration.Hub.problem ]) result
