(** The self map (docs/self.md): everything TeaIDE can name, computed from live state, so it is always current. The
    journal gives the sessions, agents, diffs and their evidence cards, comments, people, layers, Ask threads, budgets
    and the person's widgets; the workspace program gives its views, commands and layouts; the running programs give
    their module's doc comment, the messages they accept and what they draw; the rest comes from the core (packs,
    integrations, the git working tree, terminals, presence, the person's focus and arrangement, the person's layer).
    One entry per thing. Its names are derived from what is interpreted: the module name split into words, the short
    name its doc comment opens with, the view's title; the pack's views keep their hand-written English and Russian
    names, which win over a derived name another entry also has. A view's labels and figures make its [about], the
    line content is matched against. The person's layer adds names to an entry, hides entries, adds pointing words, and
    says which kinds agents may see. *)

(** Where a thing shows, which decides what can be done to it. *)
type place =
  | Panel of { view : string; dock : Protocol.dock_side }  (** In a dock, as this view. *)
  | Conversation of { goal : Protocol.goal_id }  (** In the chat of this goal. *)
  | Document  (** Opened in the centre: a file, a diff. *)
  | Presence  (** A person, followed. *)
  | Arrangement  (** A layout or a pack, switched to. *)
  | Runnable  (** A command, run. *)
  | Inside of Ref.t  (** Drawn inside another thing, opened with it: a comment in its file. *)

(** Whether a thing shows or runs now, as far as the core sees: open, with where or how, or closed. *)
type state = Open of string | Closed

(** Where it is, whether it is open, and who has it open now. *)
type where = { place : place; state : state; seen_by : string list }

(** What words can do to a thing. *)
type action = Show | Hide | Move | Focus | Chat | Follow | Switch

(** What can be done to a thing: what words do, the messages its program accepts, the commands that take it. *)
type can = { acts : action list; messages : string list; commands : string list }

(** One thing TeaIDE can name: what it is, what it is called (the title first), what it shows now, what can be done to
    it, and where. *)
type entry = private { ref : Ref.t; title : string; names : string list; about : string; can : can; where : where }

(** A running program: its module, its doc comment, the constructors of its [Msg] type and the tree it draws now. *)
type program = { module_name : string; doc : string option; accepts : string list; tree : Yojson.Safe.t option }

(** A view of the workspace program, and the module of the widget that draws it, if one does. *)
type view = { id : string; title : string; drawn_by : string option }

(** A command of the workspace program, and the view or the layout it shows, hides, toggles or switches to. *)
type command = { id : string; title : string; takes : Ref.t option }

(** Whether a terminal's program still runs, or ended with its exit code. *)
type run = Runs | Ended of int option

(** A terminal session: its id, its title, the command it runs (none for a shell), its folder, and whether it runs. *)
type terminal = { id : string; title : string; command : string option; cwd : string; run : run }

(** Which kinds of things agents may see in the map: every kind, or only these. *)
type seeing = Every_kind | Only_kinds of Ref.kind list

(** What the person arranged in the layout shown now: its name, and where each view they placed or picked shows. *)
type arranged = { layout : string option; placed : (string * string) list }

(** An integration, by its name and its title. *)
type integration = { name : string; title : string }

(** Someone in the session, and the file or the thing they have open. *)
type presence = { person : string; name : string; file : string option; item : string option }

(** The person's layer: more names for things, things hidden from the map, more pointing words, and the kinds agents
    may see. *)
type custom = { aliases : (Ref.t * string list) list; hidden : Ref.t list; pointing : string list; agents : seeing }

(** How far a machine is: this one, connected or being connected over ssh as the line says, or one the person's ssh
    knows by its alias, never the host it reaches (docs/decisions.md, "Home reads that ask"). *)
type reach = Here | Reached of string | Known

(** A machine TeaIDE can name, by its alias. *)
type machine = { alias : string; reach : reach }

(** Whether the person has an app a store lists: not, or this version, with the newer one the store has. *)
type holding = Listed | Installed of { version : string; newer : string option }

(** An app a store lists (docs/store.md): its name, title, the line it is listed with, and whether the person has it. *)
type store_app = { name : string; title : string; summary : string; holding : holding }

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
  terminals : terminal list;
  store_apps : store_app list;
  focus : Ref.t option;  (** What the person has in focus: an object a view presents, or the active file. *)
  arranged : arranged;
  today : float;  (** When the person's day began, as a Unix time. *)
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

(** The map as an agent's process sees it: only the kinds the person's layer lets agents see, and only what [shown]
    keeps, the files its namespace does not hide. *)
val for_agents : t -> shown:(Ref.t -> bool) -> t

val acted : action -> string
val json : entry -> Yojson.Safe.t
