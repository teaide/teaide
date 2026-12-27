(** What the core does with the person's commands: decisions and files itself, the rest through their owners. *)

type t

(** What a person does to a chat's queue (board L): read it, move a message up one place, send it now, or take it out. *)
type queue_act = Listed | Raised of int | Sent of int | Removed of int

(** What a person does to a room's plan: read it, write a task, retitle one, or give one to an agent by the lease seen. *)
type plan_act = Read | Written of string | Retitled of { task : int; title : string } | Given of { task : int; agent : string; lease : int option }

(** Where the commands that the kernel does not answer itself go. *)
type elsewhere = {
  widget_event :
    by:Protocol.steerer ->
    runs:(Protocol.command -> (Protocol.reply list, Protocol.problem) result Lwt.t) ->
    widget:Protocol.widget_id ->
    version:int option ->
    path:Yojson.Safe.t ->
    text:string option ->
    reply:(Protocol.reply -> unit Lwt.t) ->
    unit Lwt.t;
      (** Runs in the background, so a consent card it waits on can be answered on the same socket. *)
  widget_pointer :
    by:Protocol.steerer ->
    runs:(Protocol.command -> (Protocol.reply list, Protocol.problem) result Lwt.t) ->
    widget:Protocol.widget_id ->
    version:int option ->
    path:Yojson.Safe.t ->
    pointer:Protocol.pointer ->
    reply:(Protocol.reply -> unit Lwt.t) ->
    unit Lwt.t;
      (** In the background, as [widget_event]. *)
  tool_call :
    call:string ->
    integration:string ->
    tool:string ->
    arguments:Yojson.Safe.t ->
    reply:(Protocol.reply -> unit Lwt.t) ->
    unit Lwt.t;
      (** Runs in the background, so the socket reads the next command while a tool works; an answer whose socket closed is dropped. *)
  browser : by:Protocol.steerer -> Protocol.command -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
      (** A command of the shared browser; a look waits up to 10 s for the next frame, so a socket runs it in the background. *)
  input_submit : by:Protocol.steerer -> text:string -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  chat_say : by:Protocol.steerer -> text:string -> attachments:Protocol.chat_upload list -> session:Protocol.session_ref option -> delivery:Protocol.chat_delivery option -> addressed:string option -> groom_with:Protocol.configured_model option -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
      (** [addressed]: the room agent the composer's To chip picked, by its key; none lets the room decide. *)
  groom_step : by:Protocol.steerer -> conversation:Protocol.conversation_id -> groom:Protocol.groom_id -> Protocol.groom_step -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  chat_start : by:Protocol.steerer -> conversation:Protocol.conversation_id -> text:string -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
      (** "Do it" under an Ask thread's answer: the words start a goal of that thread, whatever they read as. *)
  chat_action : action:Protocol.provider_action -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
      (** The Chats composer's words: a question to Ask, anything else as the command line routes it, in the chat shown. *)
  chat_new :
    by:Protocol.steerer ->
    text:string ->
    place:Protocol.new_chat_place ->
    attachments:Protocol.chat_upload list ->
    waiting:string option -> groom_with:Protocol.configured_model option ->
    reply:(Protocol.reply -> unit Lwt.t) ->
    unit Lwt.t;
      (** A new chat: unfiled, which the model files by its first message, or in a project's main folder. *)
  chat_place : session:Protocol.session_ref -> change:Protocol.place_change -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
      (** Another checkout, a new worktree, another project, or back to General, for the chat's next turns. *)
  chat_delete : conversation:Protocol.conversation_id -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  review_remark :
    session:Protocol.session_ref ->
    remark:Protocol.remark_id option ->
    path:string ->
    line:Protocol.pull_line ->
    text:string ->
    reply:(Protocol.reply -> unit Lwt.t) ->
    unit Lwt.t;
  review_drop : session:Protocol.session_ref -> remark:Protocol.remark_id -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  review_send : session:Protocol.session_ref -> answer:Protocol.review_answer -> words:string -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  chat_edits : session:Protocol.session_ref -> choice:Protocol.edits_choice -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
      (** Review a chat's edits on disk file by file, or trust them, for the chat or for every chat. *)
  worktree_retire : path:string -> work:Protocol.worktree_work -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
      (** Removes a worktree TeaIDE made, when the removal rule allows it. *)
  widget_create :
    name:string option ->
    integration:string ->
    tool:string ->
    arguments:Yojson.Safe.t ->
    reply:(Protocol.reply -> unit Lwt.t) ->
    unit Lwt.t;
  widget_create_from_bus : name:string option -> source:string -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  auto_view : call:string -> value:Yojson.Safe.t -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
      (** Runs in the background, like [tool_call]. *)
  goal_stop : goal:Protocol.goal_id -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  question_stop : question:Protocol.question_id -> keep:Protocol.widget_revision option -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  question_look : question:Protocol.question_id -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  question_skip : question:Protocol.question_id -> command:string -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  goal_continue : goal:Protocol.goal_id -> budget:int -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  agent_stop : agent:Protocol.agent_id -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  agent_retry : agent:Protocol.agent_id -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  editor_focused : path:string option -> unit Lwt.t;  (** The active file of the Code screen changed. *)
  ref_focused : ref:string option -> unit Lwt.t;  (** The person put the focus on an object a view presents, or off it. *)
  chat_present : session:Protocol.session_ref option -> unit Lwt.t;  (** The person opened a chat, or left the chats. *)
  person_active : unit -> unit Lwt.t;  (** The person is at a window now, in whichever app. *)
  chat_open : widget:Protocol.widget_id -> subject:Protocol.chat_subject -> unit Lwt.t;  (** The person opened a chat line with a widget. *)
  evidence_export : scope:Protocol.evidence_scope -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
      (** Writes the evidence pack of the scope beside the journal. *)
  widget_undo : question:Protocol.question_id -> widget:Protocol.widget_id -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  widget_drop : widget:Protocol.widget_id -> unit Lwt.t;  (** Takes a widget out of this config folder's Widgets list. *)
  widget_restore : widget:Protocol.widget_id -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
      (** Writes a gone widget, or one from another config folder, into the person's own widgets. *)
  room_rule : by:Protocol.steerer -> conversation:Protocol.conversation_id -> Protocol.room_agents -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
      (** The room owner's rule for agents people bring (board L, Share → Agents). *)
  room_pause :
    by:Protocol.steerer -> conversation:Protocol.conversation_id -> agent:string -> Protocol.brought_state -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  room_remove : by:Protocol.steerer -> conversation:Protocol.conversation_id -> agent:string -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  room_offers : by:Protocol.steerer -> conversation:Protocol.conversation_id -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
      (** What the person's own device offers to bring here, and the room's rule for it. *)
  room_bring :
    by:Protocol.steerer ->
    conversation:Protocol.conversation_id ->
    Protocol.brought_runtime ->
    Protocol.brought_terms ->
    reply:(Protocol.reply -> unit Lwt.t) ->
    unit Lwt.t;
      (** A guest brings her own agent on her terms; her device's core starts it. *)
  room_owner_answer :
    by:Protocol.steerer ->
    conversation:Protocol.conversation_id ->
    agent:string ->
    ask:int ->
    Protocol.owner_answer ->
    reply:(Protocol.reply -> unit Lwt.t) ->
    unit Lwt.t;
      (** A brought agent's owner answers what it asks her from her page, as her terminal could. *)
  queue : by:Protocol.steerer -> session:Protocol.session_ref -> queue_act -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  plan : by:Protocol.steerer -> conversation:Protocol.conversation_id -> plan_act -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
}

val create : Log.t -> Workspace.t -> toolchain:Toolchain.t -> session:Protocol.session_id -> t

(** [runs] carries out a command as the sender, with their own rights: what a widget they press may do for them. *)
val handle :
  t ->
  elsewhere ->
  by:Protocol.steerer ->
  runs:(Protocol.command -> (Protocol.reply list, Protocol.problem) result Lwt.t) ->
  reply:(Protocol.reply -> unit Lwt.t) ->
  Protocol.command ->
  unit Lwt.t
