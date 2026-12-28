(** The rooms of a project's chats as the log tells them: who works in each, the plan and its leases, who is working
    now, and what each did, in the thread's words. Every room event names its chat, so one fold serves the coordinator
    that runs the room and the thread that shows it. *)

(** One room: its chat's agents, plan and lines, as of the last event folded. *)
type t = private {
  conversation : Protocol.conversation_id;
  branch : string;
  head : string;
  owner : Protocol.steerer;
  agents : Protocol.room_agent list;
  plan : Tasks.t;
  working : Protocol.room_work list;
  behind : string list;  (** The agents whose lanes lack the room's head. *)
  turns : int;
  checkpoints : int;
  lines : (float * Protocol.chat_entry) list;  (** What the thread shows of the room, each at its time. *)
}

(** Every room of the project. *)
type rooms

val empty : rooms
val step : rooms -> Protocol.event -> rooms
val of_events : Protocol.event list -> rooms

(** The ends of the turns the run before this one left open. *)
val cut_off : Protocol.event list -> Protocol.body list
val find : rooms -> Protocol.conversation_id -> t option
val agent : t -> string -> Protocol.room_agent option
val shown : t -> Protocol.room
