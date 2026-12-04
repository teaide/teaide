(** The self map (docs/self.md): everything TeaIDE can name, computed from live state, so it is always current. The
    journal gives the sessions, agents, diffs and their evidence cards, comments, people, layers and the person's
    widgets; the workspace program gives its views, commands and layouts; the running programs give their module's
    doc comment and what they draw; the rest comes from the core (packs, integrations, the git working tree, presence,
    the person's focus, the person's layer). One entry per thing. Its names are derived from what is interpreted: the
    module name split into words, the short name its doc comment opens with, the view's title; the pack's views keep
    their hand-written English and Russian names, which win over a derived name another entry also has. A view's
    labels and figures make its [about], the line content is matched against. The person's layer adds names to an
    entry, hides entries, and adds pointing words. *)

(** Where a thing shows, which decides what can be done to it. *)
type place =
  | Panel of { view : string; dock : Protocol.dock_side }  (** In a dock, as this view. *)
  | Conversation of { goal : Protocol.goal_id }  (** In the chat of this goal. *)
  | Document  (** Opened in the centre: a file, a diff. *)
  | Presence  (** A person, followed. *)
  | Arrangement  (** A layout or a pack, switched to. *)
  | Runnable  (** A command, run. *)
  | Inside of Ref.t  (** Drawn inside another thing, opened with it: a comment in its file. *)

(** Where it is and who has it open now. *)
type where = { place : place; seen_by : string list }

(** One thing TeaIDE can name: what it is, what it is called (the title first), what it shows now, and where. *)
type entry = private { ref : Ref.t; title : string; names : string list; about : string; where : where }

(** What words can do to a thing. *)
type action = Show | Hide | Move | Focus | Chat | Follow | Switch

(** A running program: its module, its doc comment and the tree it draws now. *)
type program = { module_name : string; doc : string option; tree : Yojson.Safe.t option }

(** A view of the workspace program, and the module of the widget that draws it, if one does. *)
type view = { id : string; title : string; drawn_by : string option }

(** A command of the workspace program. *)
type command = { id : string; title : string }

(** An integration, by its name and its title. *)
type integration = { name : string; title : string }

(** Someone in the session, and the file or the thing they have open. *)
type presence = { person : string; name : string; file : string option; item : string option }

(** The person's layer: more names for things, things hidden from the map, and more pointing words. *)
type custom = { aliases : (Ref.t * string list) list; hidden : Ref.t list; pointing : string list }

(** How far a machine is: this one, connected or being connected over ssh as the line says, or one the person's ssh
    knows, with the host it reaches. *)
type reach = Here | Reached of string | Known of string option

(** A machine TeaIDE can name, by its alias. *)
type machine = { alias : string; reach : reach }

(** What the core sees now besides the journal. *)
type seen = {
  views : view list;
  commands : command list;
  layouts : string list;
  packs : string list;
  programs : program list;
  integrations : integration list;
  files : string list;  (** Changed in the git working tree. *)
  present : presence list;
  machines : machine list;  (** This one first, then the ones connected, then the ones the person's ssh knows. *)
  focus : Ref.t option;  (** What the person has in focus: an object a view presents, or the active file. *)
  custom : custom;
}

type t

val unseen : seen
val no_custom : custom
val custom_of_json : Yojson.Safe.t -> (custom, [> `Custom of string ]) result
val of_live : Protocol.event list -> seen -> t
val entries : t -> entry list
val find : t -> Ref.t -> entry option
val focus : t -> Ref.t option
val named : t -> within:Protocol.goal_id option -> Ref.t list
val present : t -> presence list
val pointing : t -> string list
val can : entry -> action list
