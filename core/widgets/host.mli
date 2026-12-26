(** The project's widgets: long-lived programs drawn on the display channel only while some compositor shows them; and
    the workspace program, the stack of layers over the starter pack's desktop (docs/os.md §2), built, hot-reloaded
    and fallen back from like a widget whose program the core writes. [preview] builds the stack with a proposed main
    layer of a scope apart from the running one and compares the two; [poke] rebuilds the stack now (an accepted
    proposal wrote a layer's file). *)

type t

(** A person of the roster, the owner first: their handle, name and role, and the rights the role holds. *)
type member = { handle : string; name : string; role : Protocol.team_role; rights : string list }

(** A live invite link as [People.invites] lists it, never its secret: its id, who it admits, their role, when it stops
    admitting (seconds since the epoch), what it opens and who made it. *)
type invited = { invite : string; name : string; role : Protocol.team_role; expires : int; scope : Protocol.invite_scope; company : string option; by : string }

(** A phone or tablet paired with this computer, as [Phone.paired] lists it. *)
type paired = { device : Protocol.device_id; name : string }

(** Whether the cloud server offers its companies' sign-in by work email. *)
type sso = Sso_offered | No_sso

(** Whether the cloud server takes the local sign-in by name. *)
type local = Local_offered | No_local

(** How this computer's last sign-in in the browser ended, when it did not sign in. *)
type ended = Not_ended | Expired | Failed of string

(** The ways the cloud server offers, as last read. *)
type offered = { providers : string list; sso : sso; local : local }

(** Whether the ways the cloud server offers have been read yet. *)
type offer = Unread | Offered of offered

(** Where this computer stands with the person's TeaIDE account, as [Cloud.account] tells it. *)
type account =
  | No_cloud
  | Signed_out of { offer : offer; ended : ended }
  | Signing_in of { code : string; way : string; until : float }  (** A sign-in waits for the browser. *)
  | Signed_in of { name : string; device : string; via : string }

(** Whether an account's device is this computer. *)
type here = This_device | Elsewhere

(** The person's Wi-Fi switch for phones: on at an origin, off with the origin it would open, or off with no way on and why. *)
type wifi = Wifi_on of string | Wifi_off of string | Wifi_unavailable of string

(** What a device is, as its enrolment recorded it: a phone, a computer the core knows runs macOS, another computer,
    or unrecorded for a device enrolled before kinds were. *)
type form = Phone | Mac | Computer | Unrecorded

(** A device of the person's TeaIDE account, as [Cloud.devices] lists it. *)
type enrolled = { device : string; name : string; here : here; form : form }

(** The workspace program (docs/os.md §2): the packs whose desktop modules are starters, each with a stack of its own
    (the first is the default, which proposals change; another starter's program and stack are built only once some
    compositor shows it, so the default's first render never waits for them), the person's TeaIDE folder where their layers and the
    organization's live, and whether every layer runs or the starter alone. *)
type workspace = {
  starters : string list;
  config : string;
  compiled : string;  (** The folder compiled widgets are kept in, by a digest of their sources and of the compiler. *)
  mode : Protocol.stack_mode;
  viewers : unit -> Layers.Stack.viewer list;
      (** The people besides the owner who may come in: each one a compositor shows gets a program of their own, with
          their role layer and their own layers (docs/os.md OS-4). *)
  members : unit -> member list;  (** The roster, the one source of everyone's role. *)
  invites : unit -> invited list;  (** The invite links that still admit. *)
  secrets : Team.Invite.Scope.t -> Protocol.secret_found list;  (** What an invite with this scope would let its guest reach. *)
  paired : unit -> paired list;  (** The devices paired now. *)
  asks : unit -> Protocol.phone_ask list;  (** The phones that asked through the cloud, with their live codes. *)
  account : unit -> account;  (** This computer's standing with the cloud. *)
  enrolled : unit -> enrolled list;
  company : unit -> Cloud_wire.Company.standing option;  (** The account's devices as last read. *)
  owner : unit -> string;  (** The owner's name as people see it: the account's when signed in, else the system's, capitalised. *)
  agents : Team.Room.t -> Team.Crew.t list;  (** The agents in one chat. *)
  reach : unit -> Protocol.reach * string;  (** How a phone reaches this computer now, and at which origin. *)
  wifi : unit -> wifi;  (** The person's Wi-Fi switch for phones. *)
}

(** What a proposed layer changes: the desktop's parts, the status bar before and after, and what the layer may now
    do that it could not before. *)
type preview = {
  path : string;
  changes : Protocol.layer_change list;
  before : Protocol.status_fact list;
  after : Protocol.status_fact list;
  capabilities : Protocol.capability list;
}

(** Why a proposal has no preview. *)
type refusal = Unproposable of Protocol.layer_scope | No_stack | Unbuilt of Protocol.layer_failure

val create :
  Log.t ->
  hub:Integration.Hub.t ->
  core:Servers.Core.t ->
  project:string ->
  session:Protocol.session_id ->
  packs:string list ->
  display:Display.t ->
  workspace:workspace ->
  t
val run : t -> unit Lwt.t

val called :
  ?question:Protocol.question_id ->
  Log.t ->
  session:Protocol.session_id ->
  Consent.widget ->
  wording:Consent.wording ->
  asked:(Protocol.consent_call -> Consent.question) ->
  Integration.Hub.bound ->
  (Value.t, Value.t) result Lwt.t
val make : t -> Blueprint.order -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t

(** [runs] carries out a protocol command as the person who pressed, with their own rights: what [People] and [Phone]
    calls do for them. [path] is read in the view drawn as [version], the one the person pressed on; an event whose
    control is gone from it is dropped without a word. *)
val event :
  t ->
  by:Protocol.steerer ->
  runs:(Protocol.command -> (Protocol.reply list, Protocol.problem) result Lwt.t) ->
  widget:Protocol.widget_id ->
  version:int option ->
  path:Yojson.Safe.t ->
  text:string option ->
  reply:(Protocol.reply -> unit Lwt.t) ->
  unit Lwt.t

(** A pointer on a widget's canvas, given to the handler at [path] as [Canvas.pointer]. *)
val pointer :
  t ->
  by:Protocol.steerer ->
  runs:(Protocol.command -> (Protocol.reply list, Protocol.problem) result Lwt.t) ->
  widget:Protocol.widget_id ->
  version:int option ->
  path:Yojson.Safe.t ->
  pointer:Protocol.pointer ->
  reply:(Protocol.reply -> unit Lwt.t) ->
  unit Lwt.t

val watch : t -> sources:string list -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t

val view : t -> call:string -> value:Yojson.Safe.t -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t

(** A step of a widget's recording, from the device of the person who allowed it; none when the take is a dictation's. *)
val captured : t -> take:string -> Protocol.dictation_step -> (unit, Protocol.problem) result option

(** The Code screen's active file changed: widgets following [Teaide.activeFileFeed] get it. *)
val focus : t -> path:string option -> unit Lwt.t

val active : t -> unit Lwt.t
val entered : t -> session:Protocol.session_ref option -> unit Lwt.t

val handed : t -> widget:Protocol.widget_id -> subject:Protocol.chat_subject -> unit Lwt.t

val preview : t -> scope:Protocol.layer_scope -> source:string -> (preview, [> `Preview of refusal ]) result Lwt.t

val present : t -> Yojson.Safe.t -> unit
val poke : t -> unit

(** Whether a widget's frames and the events of its life may reach someone other than the owner: a widget with an account
    right or the right to invite people is the owner's own sheet (Your devices, People with its fresh link), withheld from
    guests and members from its first build on, even once it breaks; any other is sent. *)
val reaches : t -> Protocol.widget_id -> Display.reach

val drop : t -> widget:Protocol.widget_id -> unit

val restore : t -> widget:Protocol.widget_id -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t

val programs : t -> Self.Catalogue.program list

val desktop : t -> Layers.Desktop.t option

(** Where agents' meters report the turns they are in the middle of, for the [thinking] source. *)
val thoughts : t -> Thoughts.t

(** The Elm a model reads of each module a widget calls besides the core's library: every integration's and TeaIDE's
    own, up to its decoders and encoders; a demo double's is left out, as from the agents' listing. *)
val outlines : t -> string list

(** The modules of TeaIDE's library that call the core, as devices: [Schemes], [People], [Phone], [Cloud] and [Teaide]. *)
val hosted : Device.t list

val displayed : Value.t -> (Yojson.Safe.t, Protocol.widget_failure) result
val failure_code : Protocol.widget_failure -> string
val libraries : string list -> (string * string) list

(** What a widget shows once every source it listens to has answered, or once its patience ran out: its tree, the
    sources it listens to with how each answered, and what it shows after a press (a path of its tree, as the shell sends
    an event, with a field's text). A press runs on a copy of the widget and drops the commands it asks for: the widget
    the person sees never gets it. *)
type sighting = { tree : Yojson.Safe.t; sources : (string * answer) list; pressed : Yojson.Safe.t -> string option -> sighting option }

(** How a source stood when the widget was seen. *)
and answer =
  | Gave_items  (** A list with something in it. *)
  | Gave_none  (** An empty list: nothing yet, such as recordings before the first one. *)
  | Gave_state  (** A value that is not a list, such as a recorder standing idle. *)
  | Unanswered

(** What a widget in this state shows; nothing when it cannot draw. *)
val seen : Live.t -> sources:(string * answer) list -> sighting option

(** What the widget shows, in seconds of patience; nothing when it does not run or cannot draw. *)
val sighted : t -> Protocol.widget_id -> patience:float -> sighting option Lwt.t

(** A frame from the host's running version, with the exact version of its controls. *)
type frame = private { tree : Yojson.Safe.t; parts : Protocol.widget_part list; version : int }

val framed : t -> Protocol.widget_id -> path:string -> source:string -> (frame, Protocol.widget_failure) result Lwt.t
type probe = Delivered | Needs_person | Nothing_there

val acted :
  t ->
  widget:Protocol.widget_id ->
  version:int ->
  path:Yojson.Safe.t ->
  text:string option ->
  question:Protocol.question_id ->
  (probe, Protocol.problem) result Lwt.t

(** How the app in this folder stands: its rights and its entry checked as the host loads them, then whether the host
    runs it now. A compiler's report comes back as data. *)
val checked : t -> folder:string -> Scaffold.state
