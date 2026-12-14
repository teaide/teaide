(** The rooms of a project's chats, run on this machine: a person calls an agent into a chat by name ([@Codex …]), and
    from then on the chat is a room. Each agent works in its own lane (a worktree, [Lanes.Repo]); every turn ends in a
    checkpoint the room's branch merges by definition; the plan's tasks are claimed by lease ([Lanes.Tasks]); and an
    agent speaks to another with [Room.say]: a running turn takes it through its runtime's own verb ([turn/steer],
    Claude Code's stdin), otherwise it joins the other's queue under its name. All of it is in the log, so
    the thread shows it through [Lanes.Room]. *)

type t

(** [words] gives what people and a chat's own agent said in it; [sight] the chats a person may read, which bounds
    what that person's agents read of the room ([Lanes.Catchup]). *)
val create :
  Log.t ->
  session:Protocol.session_id ->
  agents:Agents.t ->
  project:string ->
  words:(Protocol.conversation_id -> Lanes.Catchup.message list) ->
  sight:(Protocol.steerer -> Lanes.Catchup.sight) ->
  t

(** The chat's room, when it is one. *)
val found : t -> Protocol.conversation_id -> Lanes.Room.t option

(** Hosts the [lane] integration, the files of a room agent's own lane for runtimes that write through TeaIDE, and the
    [room] integration (say, plan, retitle, claim, give, roles and narrow). People's calls carry their
    [caller]; the room's agents' calls come through their own turns. *)
val host : t -> Integration.Hub.t -> (unit, [> `Hub of Integration.Hub.problem ]) result

(** A change a person makes to a room's plan, as the [room] integration's plan, retitle and give do it. *)
type change = Write of string | Retitle of { task : int; title : string } | Give of { task : int; agent : string; lease : int option }

(** The change made by this person: the task's number, and the lease it is held by when it moved. *)
val changed : t -> Protocol.conversation_id -> by:Protocol.steerer -> change -> (int * int option, Protocol.problem) result Lwt.t

(** A chat as its room starts: its checkout, its title, who owns it, and the agent of its own model. *)
type chat = { checkout : string; title : string; owner : Protocol.steerer; agent : Model.agent option }

(** What became of a person's words in a chat. *)
type heard =
  | Not_a_room  (** No room, and no agent the project sets up was called by name. *)
  | Taken of (unit, Protocol.problem) result Lwt.t  (** The room took them: [said] kept them and an agent's queue has them. *)

(** Words that call an agent by name go to it; otherwise to the agent [addressed] names (the composer's To chip),
    else to the agent whose claim in the plan the words touch most, else the room's own agent. *)
val heard :
  t ->
  by:Protocol.steerer ->
  chat:(unit -> (chat, Protocol.problem) result Lwt.t) ->
  said:(unit -> (unit, Protocol.problem) result Lwt.t) ->
  addressed:string option ->
  Protocol.conversation_id ->
  string ->
  heard

(** A brought agent joins the chat's room, which opens if it is not one yet: its own lane, its owner, the name people
    call it by, its brand and model, and where it thinks; its key in the room. *)
val brought :
  t ->
  chat:(unit -> (chat, Protocol.problem) result Lwt.t) ->
  Protocol.conversation_id ->
  owner:Protocol.steerer ->
  name:string ->
  brand:string ->
  model:string ->
  Protocol.brought_host ->
  (string, Protocol.problem) result Lwt.t

(** How a brought agent's turns reach its owner's device, for whom each is; [None] once it is paused or gone. *)
val reached : t -> Protocol.conversation_id -> agent:string -> (Protocol.room_party -> Agents.afar) option -> unit
