(** Ask conversations as the core runs them: a person asks or follows up, a read-only session answers with the
    earlier turns recalled, and every turn and setting is an event in the checkout's store. Shared conversations are
    published for git after redaction; sheets that arrive through git are imported. A conversation starts placed in the
    worktree and on the branch the core runs in, and is linked to the worktrees of the goals started from it.  A chat's
    project and checkout are its place on this machine ([Projects.Places]); a moved thread goes to the other store. *)

type t

(** Which conversations a list shows. *)
type listing =
  | Current  (** Not archived; pinned ones first. *)
  | Pinned
  | Archived
  | Shared
  | All

val listing_of_json : Yojson.Basic.t -> listing
val listing_to_json : listing -> Yojson.Basic.t
val listing_jsonschema : Yojson.Basic.t

(** Which conversations a list shows, and how many: words they contain, where they started or are linked, and a cap. *)
type selection = { query : string option; listing : listing; worktree : string option; branch : string option; limit : int }

(** A turn just posted, and the answer its read-only session will give. *)
type posted = {
  conversation : Protocol.conversation_id;
  turn : string;
  answer : (Agents.answered, Protocol.question_fault) result Lwt.t;
}

(** TeaIDE's data folder, the person's config folder, General's folder, and the folders of the projects opened on this machine. *)
type machine = { data : string; config : string; general : string; registered : unit -> string list }

val create :
  Log.t ->
  session:Protocol.session_id ->
  project:string ->
  machine:machine ->
  agents:Agents.t ->
  hub:Integration.Hub.t ->
  (t, [> `Store of Chat.Store.error | `Home of Chat.Home.error ]) result
val person : t -> Protocol.person_id -> name:string -> colour:string -> Chat.Author.t
val migrate : t -> asker:Chat.Author.t -> (int, Protocol.problem) result

(** Closes the turns an earlier run of the core left without an end, as stopped by its restart. *)
val cut_off : t -> (unit, Protocol.problem) result

val ask : t -> author:Chat.Author.t -> context:Yojson.Safe.t -> string -> (posted, Protocol.problem) result Lwt.t
val action : t -> author:Chat.Author.t -> Protocol.provider_action -> (posted, Protocol.problem) result Lwt.t
val reply : t -> author:Chat.Author.t -> context:Yojson.Safe.t -> Protocol.conversation_id -> string -> (posted, Protocol.problem) result Lwt.t
val resumed : t -> author:Chat.Author.t -> Protocol.conversation_id -> Projects.Places.held -> Chat.Ulid.t -> (posted, Protocol.problem) result Lwt.t

(** The message a chat left unanswered because its model ran out or signed out: another model can answer it as it stands. *)
val stalled : t -> Protocol.conversation_id -> Projects.Places.held option

(** The person's words in the chat, thought through by its model and this one before any work ([Groom]). *)
val groomed :
  t ->
  author:Chat.Author.t ->
  attachments:Protocol.chat_attachment list ->
  Protocol.conversation_id ->
  Protocol.configured_model ->
  string ->
  (unit, Protocol.problem) result Lwt.t

(** The person's words, taken as the answer to what a groom asks; none when it asks nothing. *)
val groom_answered : t -> author:Chat.Author.t -> Protocol.conversation_id -> string -> (unit, Protocol.problem) result Lwt.t option

val groom_partner : t -> Protocol.conversation_id -> Protocol.groom_id -> (Protocol.configured_model, Protocol.problem) result

(** A step of the person's in a groom, and the turn it began, if any. *)
val groom_stepped :
  t -> author:Chat.Author.t -> Protocol.conversation_id -> Protocol.groom_id -> Protocol.groom_step -> (posted option, Protocol.problem) result Lwt.t

val groom_called : t -> owner:Chat.Author.t -> Agents.grooming -> (string, string) result

val steer : t -> author:Chat.Author.t -> Protocol.conversation_id -> string -> (unit, Protocol.problem) result Lwt.t option

(** A person's turn kept in the chat with no session answering it: a room's agents take it. *)
val said : t -> author:Chat.Author.t -> Protocol.conversation_id -> string -> (unit, Protocol.problem) result Lwt.t

(** A chat as its room starts: the folder of its checkout and its title. *)
type room_place = { checkout : string; title : string }

val room_place : t -> Protocol.conversation_id -> (room_place, Protocol.problem) result Lwt.t

(** What people said in the chat, and what its own agent answered before it was a room, in order. *)
val spoken : t -> Protocol.conversation_id -> Lanes.Catchup.message list
val fork : t -> author:Chat.Author.t -> Protocol.conversation_id -> turn:string -> (Protocol.conversation_id, Protocol.problem) result
val set : t -> role:Protocol.role -> author:Chat.Author.t -> Protocol.conversation_id -> Protocol.conversation_setting -> (unit, Protocol.problem) result Lwt.t

(** Takes a chat off every list for good: one [author] started stops working and is deleted, another's is only hidden. The owner is one person in every project here, a guest only in this one. *)
val deleted : t -> role:Protocol.role -> author:Chat.Author.t -> Protocol.conversation_id -> (unit, Protocol.problem) result Lwt.t
val command : t -> role:Protocol.role -> author:Chat.Author.t -> Protocol.command -> (Protocol.reply option, Protocol.problem) result Lwt.t
val listed : t -> selection -> Yojson.Safe.t
val shown : t -> Protocol.conversation_id -> (Yojson.Safe.t, Protocol.problem) result
val cited : t -> commit:string -> Yojson.Safe.t Lwt.t
val exported : t -> Protocol.conversation_id -> (Yojson.Safe.t, Protocol.problem) result
val recall : t -> Protocol.conversation_id -> string option
val recorded : t -> int -> (int * Protocol.reply list) Lwt.t
val grown : t -> unit Lwt.t
val watch : t -> owner:Chat.Author.t -> arrived:(Protocol.session_ref -> Projects.Places.held -> unit Lwt.t) -> unit Lwt.t
val chat_rows : t -> viewer:Chat.Author.t -> Yojson.Safe.t Lwt.t
val chat_state : t -> Protocol.session_ref -> Protocol.chat_state option

(** Queues words behind the chat's turn under way. *)
val waits : t -> Protocol.session_ref -> Projects.Places.queued -> unit

(** What became of words sent to a chat: its turn under way took them, now or queued behind it, or they began a turn. *)
type sent = Taken | Began of posted

val sent :
  t ->
  author:Chat.Author.t ->
  by:Protocol.steerer ->
  attachments:Protocol.chat_attachment list ->
  context:Yojson.Safe.t ->
  delivery:Protocol.chat_delivery option ->
  Protocol.conversation_id ->
  string ->
  (sent, Protocol.problem) result Lwt.t

(** The words queued behind the turns of the chats: each goes to its chat once the chat works no more. *)
module Deliveries : sig
  type t

  val create :
    Log.t ->
    session:Protocol.session_id ->
    state:(Protocol.session_ref -> Protocol.chat_state option) ->
    send:(Chats.Delivery.message -> Protocol.chat_delivery -> Protocol.reply Lwt.t) ->
    t

  val sent : t -> Chats.Delivery.message -> Protocol.chat_delivery -> Protocol.reply Lwt.t
  val run : t -> unit Lwt.t
end

(** Words sent to a chat that has moved on from this project: queued for the core it moved to, after its turn, or
    [None] while the chat is still here. *)
val forwarded : t -> Protocol.session_ref -> Projects.Places.queued -> (unit, Protocol.problem) result option

(** The model a chat answers with: the one chosen for it, else the one that answered it last, else the project's model.json. *)
val mark : t -> Protocol.session_ref -> string option
val destination : t -> Protocol.conversation_id -> Chats.destination
val chat : t -> Protocol.session_ref -> (Yojson.Safe.t, Protocol.problem) result Lwt.t

(** What a chat's agents changed, file by file, each with how the person ruled it, what else its checkout holds uncommitted, and whether its edits on disk are
    looked at file by file or trusted ([Protocol.chat_changes], [Sessions.Oversight]). *)
val changes : t -> Protocol.session_ref -> (Yojson.Safe.t, Protocol.problem) result Lwt.t

val edits_chosen : t -> Protocol.session_ref -> Protocol.edits_choice -> (unit, Protocol.problem) result

(** The checkout a chat works in, as the editor beside it reads it. *)
val checkout : t -> Protocol.session_ref -> (Chat_files.t, Protocol.problem) result Lwt.t
val projects : t -> Yojson.Safe.t Lwt.t
val window : t -> viewer:Chat.Author.t -> Yojson.Safe.t Lwt.t
val folders : t -> string list
val reach : t -> string -> (Projects.Core.route, Protocol.problem) result Lwt.t

val begun :
  t ->
  author:Chat.Author.t ->
  attachments:Protocol.chat_attachment list ->
  groom_with:Protocol.configured_model option ->
  Protocol.new_chat_place ->
  string ->
  (Protocol.conversation_id * Projects.Placement.t, Protocol.problem) result Lwt.t

val handed : t -> Agents.moving -> (Agents.moved_chat, string) result Lwt.t
val branched : t -> Agents.branching -> (Projects.Ownership.made, string) result Lwt.t
val unbranched : t -> Agents.unbranching -> (string, string) result Lwt.t
val reviewed : t -> Agents.reviewing -> (Agents.reviewed, string) result Lwt.t

(** Puts a chat on the model its turn names; the turn's words go on there once it ends, and never twice on one model. *)
val switched : t -> owner:Chat.Author.t -> Agents.switching -> (Agents.switched, string) result Lwt.t

(** The helpers a chat's turn asks for, each with its model: the chat's own, or the one its words mean, which may be on
    a plan only when [owner] is who the turn answers. *)
val hired : t -> owner:Chat.Author.t -> Agents.crew -> (Agents.hired * Agents.hired list, string) result Lwt.t

(** A comment of the person's own on a line of the chat's pull request, new or in place of one that is not sent. *)
val remarked : t -> Protocol.session_ref -> Protocol.remark_id option -> path:string -> line:Protocol.pull_line -> string -> (unit, Protocol.problem) result Lwt.t

val unremarked : t -> Protocol.session_ref -> Protocol.remark_id -> (unit, Protocol.problem) result

(** Sends the chat's review to GitHub, once at a time. *)
val review_sent : t -> Protocol.session_ref -> answer:Protocol.review_answer -> words:string -> (unit, Protocol.problem) result Lwt.t

val plainly : Protocol.problem -> string

val worked : t -> by:Protocol.steerer -> Agents.working -> (unit, Protocol.problem) result Lwt.t
val readied : t -> string -> unit Lwt.t
val stopped : t -> Protocol.question_id -> (unit, Protocol.problem) result

val unstarted : t -> Protocol.session_ref -> Projects.Places.held -> string -> unit Lwt.t
val release : t -> (Protocol.session_ref -> Projects.Places.held -> unit Lwt.t) -> unit Lwt.t
val placed : t -> Protocol.session_ref -> Protocol.place_change -> (unit, Protocol.problem) result Lwt.t
val retired : t -> string -> Protocol.worktree_work -> (unit, Protocol.problem) result Lwt.t

val started :
  t -> by:Protocol.steerer -> attachments:Protocol.chat_attachment list -> Protocol.conversation_id -> string -> (Protocol.goal_id, Protocol.problem) result Lwt.t
