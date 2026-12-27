module Widget_fields = struct
  open Jsonkit.Primitives
  open Derived.Lenient

  type t = { body : Derived.Foreign.t option; [@option] title : string option [@option] } [@@deriving of_json]
end

(** What the log says of a widget's tree. *)
type looks = { shape : Protocol.widget_shape; parts : Protocol.widget_part list }

(** A view a widget drew, with the display version it went out as. *)
type drawn = { value : Value.t; looks : looks; version : int }

(** How a widget's last view stands against its model. *)
type view =
  | Current of drawn  (** Drawn from the model as it is. *)
  | Behind of drawn  (** The model moved on since; drawn again once a compositor shows the widget. *)

(** A widget whose file compiled, with a digest of what each source last fed it, and its latest views its events are read against. *)
type running = { program : Interp.t; manifest : Manifest.t; live : Live.t; fed : (string * string) list; view : view; renders : Renders.t }

(** What became of a widget file the last time it was built. *)
type built =
  | Running of running
  | Waiting of string  (** Not built: an integration it imports is still connecting; its title. *)
  | Broken of Protocol.widget_failure

(** A widget file as last built, with the digest of its source and of the integrations it imports, and its module's doc comment. *)
type entry = { stamp : string; generation : int; key : Digest.t; source : (string * Digest.t) option; built : built; doc : string option; accepts : string list }

(** Where a widget's program comes from: a file of its own, an entry of an app's folder, or an app whose [app.json] does not parse. *)
type making = Alone of string | Entry of { folder : string; app : Apps.App.t } | Unreadable of { folder : string; report : string }

(** Whether the sources moved a widget's model on. *)
type course = Still | Moved

(** Where a folder of workspace packs is: one TeaIDE was started with, or the project's own [packs] folder. *)
type pack_folder = Shipped_packs | Project_packs

(** Where a widget file comes from: the person's config folder, an app the IDE Store installed there, the project's own
    folders, or a workspace pack, by the pack's name and its folder. *)
type origin = Personal | Installed | Project | Pack of { pack : string; folder : pack_folder }

(** Whether the widget files were read yet, and the names found then. *)
type scan = Unscanned | Scanned of string list

(** Whether a widget's appearance in chats is up, or spent: a cover past its seconds stays down until its view stops asking. *)
type showing = Up | Spent

(** Where a widget with access to chats appears now, since when, and whether it is still up. *)
type appearing = { place : Protocol.chat_place; since : float; showing : showing }

(** A countdown of the person's time in TeaIDE: the source that names it, and the time they had spent when it began. *)
type countdown = { named : string; from : float }

type member = { handle : string; name : string; role : Protocol.team_role; rights : string list }
type invited = { invite : string; name : string; role : Protocol.team_role; expires : int; scope : Protocol.invite_scope; company : string option; by : string }
type paired = { device : Protocol.device_id; name : string }
type sso = Sso_offered | No_sso

type local = Local_offered | No_local
type ended = Not_ended | Expired | Failed of string
type offered = { providers : string list; sso : sso; local : local }
type offer = Unread | Offered of offered

type account =
  | No_cloud
  | Signed_out of { offer : offer; ended : ended }
  | Signing_in of { code : string; way : string; until : float }
  | Signed_in of { name : string; device : string; via : string }
type here = This_device | Elsewhere
type wifi = Wifi_on of string | Wifi_off of string | Wifi_unavailable of string

type form = Phone | Mac | Computer | Unrecorded
type enrolled = { device : string; name : string; here : here; form : form }

(** What the cloud tells a widget that listens, by the name it listens to. *)
type cloud_feed =
  | Of_account [@name "cloud.account"]
  | Of_devices [@name "cloud.devices"]
  | Of_waiting [@name "cloud.waiting"]
  | Of_owner [@name "cloud.owner"]
  | Of_company [@name "cloud.company"]
[@@deriving of_json] [@@compact_variants]

(** What the sources a widget follows answer, and what its calls read and answer. *)
module Fed = struct
  open Jsonkit.Primitives
  open Derived.Lenient

  (** A source the widget has no right to, and why. *)
  type refused = { error : string } [@@deriving to_json]

  (** The project's folder name and the computer's offset from UTC in minutes. *)
  type project = { project : string; offset : int } [@@deriving to_json]

  type wifi_state = On [@name "on"] | Off [@name "off"] | Unavailable [@name "unavailable"] [@@deriving to_json] [@@compact_variants]

  (** Whether phones on this Wi-Fi reach the computer. *)
  type wifi = { state : wifi_state; origin : string option; [@option] [@drop_default] report : string option [@option] [@drop_default] }
  [@@deriving to_json]

  type reach = { reach : string; origin : string; wifi : wifi } [@@deriving to_json]

  type account_state = Unconfigured [@name "unconfigured"] | Signed_out [@name "signed_out"] | Signing_in [@name "signing_in"] | Signed_in [@name "signed_in"]
  [@@deriving to_json] [@@compact_variants]

  (** This computer's standing with the cloud: who is signed in, or the ways to sign in and how the last try ended, or the code of the one under way. *)
  type account = {
    state : account_state;
    name : string option; [@option] [@drop_default]
    device : string option; [@option] [@drop_default]
    via : string option; [@option] [@drop_default]
    providers : string list option; [@option] [@drop_default]
    sso : string option; [@option] [@drop_default]
    local : string option; [@option] [@drop_default]
    ended : string option; [@option] [@drop_default]
    report : string option; [@option] [@drop_default]
    code : string option; [@option] [@drop_default]
    way : string option; [@option] [@drop_default]
    until : int option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type owner = { name : string } [@@deriving to_json]

  type device_kind = This [@name "this"] | Cloud [@name "cloud"] | Paired [@name "paired"] [@@deriving to_json] [@@compact_variants]
  type device_form = Phone [@name "phone"] | Mac [@name "mac"] | Computer [@name "computer"] | Unknown [@name "unknown"] [@@deriving to_json] [@@compact_variants]

  (** A device of the account, or a phone paired with this computer. *)
  type device = { device : string; name : string; kind : device_kind; form : device_form } [@@deriving to_json]

  type cloud_call = Sign_out [@name "sign_out"] | Revoke [@name "revoke"] | Sign_in [@name "sign_in"] [@@deriving to_json] [@@compact_variants]

  (** A question about the account that waits for the person, asked by this widget. *)
  type waiting = { call : cloud_call; device : string option [@option] [@drop_default] } [@@deriving to_json]

  type invited = { invite : string; name : string; role : string; expires : int; scope : Derived.Foreign.t; company : string option; [@option] [@drop_default] by : string } [@@deriving to_json]
  type paired = { device : string; name : string } [@@deriving to_json]

  (** A phone that asked through the cloud and its live code. *)
  type asked = { pairing : string; name : string; code : string; expires : float } [@@deriving to_json]

  (** The secrets an invite would let out, for the owner's chat and for the project. *)
  type secrets = { chat : string option; [@option] this_chat : Derived.Foreign.t list; project : Derived.Foreign.t list } [@@deriving to_json]

  type agent = { name : string; model : string; colour : string; mark : string option [@option] } [@@deriving to_json]
  type member = { handle : string; name : string; role : string; rights : string list } [@@deriving to_json]

  (** The file the Code screen shows, if any. *)
  type active = { path : string option [@option] } [@@deriving to_json]

  (** Where a person in the session is. *)
  type place = { item : string option [@option] [@drop_default] } [@@deriving of_json]

  (** A person in the session as the [people] source holds them; the rest of their fields pass through. *)
  type present = { role : string option; [@option] [@drop_default] name : string option; [@option] [@drop_default] here : place option [@option] [@drop_default] }
  [@@deriving of_json]

  (** What the source [people] adds to a person in the session. *)
  type rostered = { owner : bool; role : string; handle : string } [@@deriving to_json]

  (** The file a widget asks the Code screen to open, and where. *)
  type opening = {
    path : string;
    line : int option; [@option] [@drop_default]
    column : int option; [@option] [@drop_default]
    changes : string option; [@option] [@drop_default]
    commit : string option; [@option] [@drop_default]
  }
  [@@deriving of_json]

  type opened = { path : string } [@@deriving to_json]

  (** A widget a widget asks to make for one tool of an integration. *)
  type ordered = {
    integration : string;
    tool : string;
    name : string option; [@option] [@drop_default]
    arguments : Derived.Foreign.t option; [@option] [@drop_default]
  }
  [@@deriving of_json]

  type made = { widget : string } [@@deriving to_json]

  (** The clip a widget deletes. *)
  type deleting = { clip : string } [@@deriving of_json]

  (** A task of the terminal integration. *)
  type task = { name : string; command : string } [@@deriving of_json]

  type tasks = { tasks : task list } [@@deriving of_json]
end

type workspace = {
  starters : string list;
  config : string;
  compiled : string;  (** The folder compiled widgets are kept in, by a digest of their sources and of the compiler. *)
  mode : Protocol.stack_mode;
  viewers : unit -> Layers.Stack.viewer list;
  members : unit -> member list;
  invites : unit -> invited list;
  secrets : Team.Invite.Scope.t -> Protocol.secret_found list;
  paired : unit -> paired list;
  asks : unit -> Protocol.phone_ask list;
  account : unit -> account;
  enrolled : unit -> enrolled list;
  company : unit -> Cloud_wire.Company.standing option;
  owner : unit -> string;
  agents : Team.Room.t -> Team.Crew.t list;
  reach : unit -> Protocol.reach * string;
  wifi : unit -> wifi;
}

type preview = {
  path : string;
  changes : Protocol.layer_change list;
  before : Protocol.status_fact list;
  after : Protocol.status_fact list;
  capabilities : Protocol.capability list;
}

type refusal = Unproposable of Protocol.layer_scope | No_stack | Unbuilt of Protocol.layer_failure

(** Whether the stack last built whole, or runs something less (the last good stack, a prefix, or nothing new). *)
type standing = Whole | Partial

(** The workspace program as last resolved: its sources, how it stood and how each layer stood, what
    [workspace.context] tells its programs, the integrations' generation it was built against, and the last stack
    that built whole. *)
type stacked = {
  found : Layers.Stack.t option;
  standing : standing;
  states : (Layers.Stack.layer * Layers.Stack.state) list;
  context : Yojson.Safe.t;
  generation : int;
  last_good : Layers.Stack.t option;
}

(** A build of the stack that drew a desktop, not yet running. *)
type candidate = { compiled : Interp.t; manifest : Manifest.t; started : Live.t; fed_with : (string * string) list }

type t = {
  log : Log.t;
  hub : Integration.Hub.t;
  core : Servers.Core.t;  (** The core's root job, parent of each app server's job, and the mounts the servers answer. *)
  serving : (string, Job.t) Hashtbl.t;  (** The job of each app server running now, by its scheme. *)
  project : string;
  folders : (string * origin) list;  (** Where widgets are read from, the person's own first: an earlier folder's widget wins. *)
  provenances : (string, Consent.provenance) Hashtbl.t;  (** Where each widget's program came from the last time the host read it, for its calls' consent. *)
  own : Config_folder.t;  (** The person's config folder, whose identity personal-place events carry. *)
  mutable scanned : scan;  (** The widget files the host found the last time it read them. *)
  packs : (string * pack_folder) list;  (** Folders of workspace packs, one folder per pack; an earlier folder's pack wins over a later one's. *)
  packed : (string, string) Hashtbl.t;  (** The widgets of packs already announced, with their pack. *)
  teaide : Device.t list;
  brief : string;
  session : Protocol.session_id;
  entries : (string, entry) Hashtbl.t;
  titles : (string, string) Hashtbl.t;  (** The title of each app's entry widget, as its app.json gives it. *)
  reach : (string, Display.reach) Hashtbl.t;  (** Whether each widget's frames and log may reach others than the owner, from its last manifest. *)
  lock : Lwt_mutex.t;  (** Held while widgets are built and drawn, never while one waits for a person or a slow answer. *)
  late : (string, (Interp.t * unit Lwt.t) list) Hashtbl.t;  (** The calls each widget still waits for, outside [lock], with the program that made them. *)
  mutable refresh_rights : unit -> unit Lwt.t;  (** Apply newly granted app rights before delivering input. *)
  watchers : (int, string list) Hashtbl.t;  (** The sources each open [source.watch] follows, by a number of its own. *)
  watcher : int ref;
  viewer : (Interp.t, Protocol.widget_failure) result Lazy.t;  (** The program that draws any value with [Auto.view]. *)
  active : string option ref;  (** The Code screen's active file as a shell last reported it. *)
  focused : unit Lwt_condition.t;  (** Signalled when [active] or [people] changes. *)
  people : Yojson.Safe.t ref;  (** Who is in the session now, as the [people] source answers it. *)
  thoughts : Thoughts.t;  (** The model turns agents are in the middle of, as the [thinking] source answers them. *)
  display : Display.t;
  clocks : (string, Clock.t) Hashtbl.t;  (** Each ticking widget's clock, by its name. *)
  rows : ((int * scan) * (string * Yojson.Safe.t) list) ref;  (** The log's rows, by the log's length and the widget files they were folded at. *)
  digests : (string, Yojson.Safe.t * string) Hashtbl.t;  (** Each source's data as last digested. *)
  workspace : workspace;
  mutable stacked : ((string * Layers.Stack.viewer) * stacked ref) list;  (** Each starter pack's stack for each viewer, the default pack's owner's first. *)
  requested : (string, unit) Hashtbl.t;  (** The other starters' and viewers' programs some compositor has shown, built from then on. *)
  poked : unit Lwt_condition.t;  (** Signalled when a layer's file changed through the core. *)
  woken : unit Lwt_condition.t;  (** Signalled when what [workspace.context] says changed. *)
  mutable commands : Project_command.stamp;  (** When [.teaide/commands.json] was last hosted as the [Commands] integration. *)
  mutable stay : Chat_api.Stay.t;  (** How long the person has been in TeaIDE, in any app. *)
  countdowns : (string, countdown) Hashtbl.t;  (** The countdown each widget in the bar runs, by its name. *)
  mutable presence : Chat_api.Presence.t;  (** Whether the person is in a chat now, and how long they have been in chats. *)
  minute : float;  (** Seconds of the core's clock in a minute of chats: 60, or what [TEAIDE_CHAT_MINUTE] says for tests. *)
  turned : (int * Chat_api.Activity.turn option) ref;  (** The newest turn of any chat, by the log's length it was found at. *)
  appearing : (string, appearing) Hashtbl.t;  (** Each widget that appears in chats, by its name. *)
  handed : (string, Protocol.chat_subject) Hashtbl.t;  (** What the person last opened with each widget from a chat line, by its name. *)
  questions : (int * (Protocol.widget_id * string) list) ref;  (** Each widget's open consent questions, by the log's length they were folded at. *)
}

(** Who a widget's calls answer to: the person whose own input event they follow, at the control of that path, or
    nobody when its init, a source or a timer set them going. *)
type audience =
  | Nobody
  | Probe of { needs_person : unit -> unit; nothing_there : unit -> unit; question : Protocol.question_id }
  | Person of {
      by : Protocol.steerer;
      control : Yojson.Safe.t;
      reply : Protocol.reply -> unit Lwt.t;
      runs : Protocol.command -> (Protocol.reply list, Protocol.problem) result Lwt.t;  (** A command as this person, with their own rights. *)
    }

(** What widgets can listen to at one moment: the log's rows, then the integrations' data, the host that answers their calls, and whom they answer. *)
type bus = { rows : (string * Yojson.Safe.t) list; host : t; audience : audience; widget : Protocol.widget_id; manifest : Manifest.t }

let audio_calls : (string * [ `Record | `Stop | `Delete ]) list = [ ("audio.record", `Record); ("audio.stop", `Stop); ("audio.delete", `Delete) ]

let audio_sources : (string * [ `Recorder | `Clips ]) list = [ ("clip.changed", `Recorder); ("audio.clips", `Clips) ]

let starter_module pack = String.concat "" (List.map String.capitalize_ascii (String.split_on_char '-' pack))

let wanted (t : t) (pack, viewer) =
  let key = pack ^ "/" ^ Layers.Stack.suffix viewer in
  let names =
    match viewer with
    | Layers.Stack.Owner -> [ starter_module pack; starter_module pack ^ "Workspace" ]
    | Member _ -> [ starter_module pack ^ "Workspace" ^ Layers.Stack.suffix viewer ]
  in
  (Some pack = List.nth_opt t.workspace.starters 0 && viewer = Layers.Stack.Owner)
  || Hashtbl.mem t.requested key
  ||
  let shown = List.exists (fun name -> Display.shown t.display (Widget_id name) = Shown) names in
  if shown then Hashtbl.replace t.requested key ();
  shown

let last_good_file (workspace : workspace) pack =
  if Some pack = List.nth_opt workspace.starters 0 then "stack.json" else "stack-" ^ pack ^ ".json"

let fresh_stack last_good = { found = None; standing = Partial; states = []; context = `Null; generation = -1; last_good }

let hosted =
  List.concat_map
    (Result.fold ~ok:(fun device -> [ device ]) ~error:(fun _ -> []))
    [
      Device.hosted ~name:"Schemes" ~source:Library.schemes
        ~calls:[ ("schemes.list", Value.Pure); ("schemes.read", Value.Pure) ];
      Device.hosted ~name:"People" ~source:Library.people
        ~calls:
          [
            ("people.invite", Value.Irreversible { question = "make an invite link to this project"; declined = Value.V_string "declined" });
            ("people.revoke", Value.Irreversible { question = "revoke an invite link to this project"; declined = Value.V_string "declined" });
          ];
      Device.hosted ~name:"Browse" ~source:Library.browse
        ~calls:
          [
            ("browse.look", Value.Pure);
            ("browse.fit", Value.Pure);
            ("browse.pins", Value.Pure);
            ("browse.open", Value.Pure);
            ("browse.input", Value.Pure);
            ("browse.go", Value.Pure);
            ("browse.copy", Value.Pure);
            ("browse.hand_back", Value.Pure);
            ("browse.hover", Value.Pure);
            ("browse.pick", Value.Pure);
            ("browse.pin", Value.Pure);
            ("browse.resolve", Value.Pure);
            ("browse.logs", Value.Pure);
            ("browse.forget", Value.Irreversible { question = "sign the shared browser out of a site, or of every site"; declined = Value.V_string "declined" });
          ];
      Device.hosted ~name:"Brought" ~source:Library.brought
        ~calls:
          [
            ("brought.rule", Value.Irreversible { question = "set whether people may bring their own agents into this chat, and their rules"; declined = Value.V_string "declined" });
            ("brought.offers", Value.Pure);
            ("brought.bring", Value.Irreversible { question = "bring your own agent into this chat, on your terms"; declined = Value.V_string "declined" });
            ("brought.pause", Value.Irreversible { question = "pause or resume an agent in this chat"; declined = Value.V_string "declined" });
            ("brought.remove", Value.Irreversible { question = "take an agent out of this chat"; declined = Value.V_string "declined" });
            ("brought.answer", Value.Irreversible { question = "answer what your own agent asks you"; declined = Value.V_string "declined" });
            ("brought.ask", Value.Irreversible { question = "say this in the chat, as you, to one of its agents"; declined = Value.V_string "declined" });
            ("brought.groom", Value.Irreversible { question = "take the next step of a task two models think through in this chat"; declined = Value.V_string "declined" });
            ("brought.undo_widget", Value.Irreversible { question = "undo this widget change"; declined = Value.V_string "declined" });
          ];
      Device.hosted ~name:"Presence" ~source:Library.presence ~calls:[ ("presence.read", Value.Pure); ("presence.typing", Value.Pure) ];
      Device.hosted ~name:"Queue" ~source:Library.queue
        ~calls:
          [
            ("queue.list", Value.Pure);
            ("queue.raise", Value.Irreversible { question = "move a queued message of this chat one place up"; declined = Value.V_string "declined" });
            ("queue.send", Value.Irreversible { question = "send a queued message of this chat now"; declined = Value.V_string "declined" });
            ("queue.remove", Value.Irreversible { question = "take a queued message out of this chat's queue"; declined = Value.V_string "declined" });
          ];
      Device.hosted ~name:"Running" ~source:Library.running
        ~calls:
          [ ("running.look", Value.Pure); ("running.skip", Value.Irreversible { question = "end the command this chat's agent runs now"; declined = Value.V_string "declined" }) ];
      Device.hosted ~name:"Review" ~source:Library.review
        ~calls:
          [
            ("review.remark", Value.Irreversible { question = "put a comment in your review of this chat's pull request"; declined = Value.V_string "declined" });
            ("review.drop", Value.Irreversible { question = "take a comment out of your review of this chat's pull request"; declined = Value.V_string "declined" });
            ("review.send", Value.Irreversible { question = "send your review of this chat's pull request to GitHub, under your name"; declined = Value.V_string "declined" });
          ];
      Device.hosted ~name:"Bars" ~source:Library.bars
        ~calls:[ ("bars.place", Value.Irreversible { question = "put an app in the app bar, or take it out of it"; declined = Value.V_string "declined" }) ];
      Device.hosted ~name:"Spend" ~source:Library.spend ~calls:[ ("spend.read", Value.Pure) ];
      Device.hosted ~name:"Plan" ~source:Library.plan
        ~calls:
          [
            ("plan.read", Value.Pure);
            ("plan.write", Value.Irreversible { question = "add a task to this room's plan"; declined = Value.V_string "declined" });
            ("plan.retitle", Value.Irreversible { question = "rename a task of this room's plan"; declined = Value.V_string "declined" });
            ("plan.give", Value.Irreversible { question = "give a task of this room's plan to an agent"; declined = Value.V_string "declined" });
          ];
      Device.hosted ~name:"Phone" ~source:Library.phone
        ~calls:
          [
            ("phone.pair", Value.Irreversible { question = "pair a new phone or tablet with this computer"; declined = Value.V_string "declined" });
            ("phone.revoke", Value.Irreversible { question = "unpair a phone or tablet from this computer"; declined = Value.V_string "declined" });
            ("phone.decline", Value.Irreversible { question = "turn down a phone that asked to pair through the cloud"; declined = Value.V_string "declined" });
            ("phone.test", Value.Irreversible { question = "send a test notification to a paired phone or tablet"; declined = Value.V_string "declined" });
            ("phone.wifi", Value.Irreversible { question = "let phones on this Wi-Fi reach this computer, or stop them"; declined = Value.V_string "declined" });
          ];
      Device.hosted ~name:"Cloud" ~source:Library.cloud
        ~calls:
          [
            ("cloud.sign_in", Value.Irreversible { question = "sign this computer in to your TeaIDE account"; declined = Value.V_string "declined" });
            ("cloud.sign_in_stop", Value.Irreversible { question = "stop signing this computer in to your TeaIDE account"; declined = Value.V_string "declined" });
            ("cloud.sign_in_reopen", Value.Irreversible { question = "open the TeaIDE sign-in page in the browser again"; declined = Value.V_string "declined" });
            ("cloud.sign_out", Value.Irreversible { question = "sign this computer out of your TeaIDE account"; declined = Value.V_string "declined" });
            ("cloud.revoke", Value.Irreversible { question = "remove a device from your TeaIDE account"; declined = Value.V_string "declined" });
            ("cloud.company", Value.Irreversible { question = "set up or change your company in the TeaIDE cloud"; declined = Value.V_string "declined" });
          ];
      Device.hosted ~name:"Media" ~source:Library.media
        ~calls:[ ("media.load", Value.Egress { declined = Error (Value.V_string "declined") }) ];
      Device.hosted ~name:"Audio" ~source:Library.audio ~calls:(List.map (fun (name, _) -> (name, Value.Pure)) audio_calls);
      Device.hosted ~name:"Teaide"
       ~source:
         (let open Elm_source in
          let called name kernel =
            Declaration.Value
              {
                doc = None;
                annotation = Some (Type.Function (Build.named ~qualifier:"Encode" "Value" [], Build.named "Task" [ Build.named "String" []; Build.named ~qualifier:"Decode" "Value" [] ]));
                name = Lower.known name;
                arguments = [ Build.bound "arguments" ];
                body = Build.apply (Build.value "Elm.Kernel.Agent" "call") [ String kernel; Build.variable "arguments" ];
              }
          in
          File.print
            {
              name = Module_name.known "Teaide";
              exposing = Only (Build.exposed_value "activeFileFeed", [ Build.exposed_value "createWidget"; Build.exposed_value "openFile" ]);
              doc =
                Some
                  "TeaIDE itself. createWidget writes Name.elm into the person's own widgets over one integration tool from { integration, tool, arguments, name (optional) }, answers { widget }, and fails with a problem code. openFile opens { path, line (optional), column (optional), changes (optional: \"head\" or \"index\", to compare the file with its last commit or its staged version), commit (optional: a commit hash, to show what that commit changed in the file) } in the Code screen of the person who pressed, answers { path }, and fails with unattended when nobody pressed, or with malformed. activeFileFeed follows the file open in the Code screen as { path }, path null when none is.";
              imports =
                [
                  Build.import ~exposing:(Only (Build.exposed_type "Task", [])) "Agent";
                  Build.import ~alias:"Decode" "Json.Decode";
                  Build.import ~alias:"Encode" "Json.Encode";
                  Build.import "Live";
                ];
              declarations =
                [
                  Value
                    {
                      doc = None;
                      annotation =
                        Some
                          (Type.Function
                             (Type.Function (Build.named ~qualifier:"Decode" "Value" [], Variable (Lower.known "msg")), Build.named "Sub" [ Variable (Lower.known "msg") ]));
                      name = Lower.known "activeFileFeed";
                      arguments = [ Build.bound "toMsg" ];
                      body = Build.apply (Build.value "Live" "listen") [ String "teaide.active_file"; Build.variable "toMsg" ];
                    };
                  called "createWidget" "teaide.create_widget";
                  called "openFile" "teaide.open_file";
                ];
            })
       ~calls:
         [
           ("teaide.create_widget", Value.Irreversible { question = "teaide: create_widget"; declined = Value.V_string "declined" });
           ("teaide.open_file", Value.Pure);
         ];
    ]

let compiler =
  lazy
    (match Unix.stat Sys.executable_name with
    | { st_dev; st_ino; st_size; st_mtime; _ } -> Some (Sys.executable_name, st_dev, st_ino, st_size, st_mtime)
    | exception Unix.Unix_error _ -> None)

let compiled ~folder devices sources ~entries =
  match Lazy.force compiler with
  | None -> Lang.compile_modules (Lang.Calls.plugging devices Lang.Calls.pure) sources ~entries
  | Some build -> (
      let read source =
        let lexbuf = Lexing.from_string source in
        let rec next line kept =
          match Parse.Lexer.token lexbuf with
          | Token EOF -> Ok (List.rev kept)
          | Token token -> next line (`Token (token, lexbuf.lex_start_p.pos_cnum - line) :: kept)
          | Line_start start -> next start kept
          | Skip -> next line (`Space :: kept)
          | exception _ -> Error source
        in
        next 0 []
      in
      let imported =
        List.concat_map
          (fun (_, source) ->
            let rec named = function
              | (Parse.Parser.IMPORT : Parse.Parser.token) :: (UCNAME name | UCNAME_PATH name) :: rest -> name :: named rest
              | _ :: rest -> named rest
              | [] -> []
            in
            named (List.filter_map (function `Token (token, _) -> Some token | `Space -> None) (Result.value ~default:[] (read source))))
          sources
      in
      let reached =
        List.filter_map
          (fun (device : Device.t) ->
            match device with
            | Api api when not (List.mem (Api.name api) imported) -> None
            | Hosted hosted when not (List.mem hosted.name imported) -> None
            | plugged -> Some (read (Device.source plugged)))
          devices
      in
      let file = Filename.concat folder (Digest.to_hex (Digest.string (Marshal.to_string (build, entries, sources, reached) [])) ^ ".bin") in
      match In_channel.with_open_bin file (fun channel -> (Marshal.from_channel channel : Lang.t list)) with
      | modules -> Ok modules
      | exception (Sys_error _ | End_of_file | Failure _) ->
          let made = Lang.compile_modules (Lang.Calls.plugging devices Lang.Calls.pure) sources ~entries in
          Result.iter
            (fun modules ->
              try
                (match Sys.mkdir folder 0o700 with () -> () | exception Sys_error _ -> ());
                let written = Filename.temp_file ~temp_dir:folder "compiling" ".bin" in
                Out_channel.with_open_bin written (fun channel -> Marshal.to_channel channel modules []);
                Sys.rename written file
              with Sys_error _ -> ())
            made;
          made)

let create log ~hub ~core ~project ~session ~packs ~display ~workspace =
  {
    core;
    serving = Hashtbl.create 2;
    workspace;
    requested = Hashtbl.create 2;
    stacked =
      List.map
        (fun pack ->
          ( (pack, Layers.Stack.Owner),
            ref
              (fresh_stack
                 (let path = List.fold_left Filename.concat project [ ".teaide"; "os"; "last-good"; last_good_file workspace pack ] in
                  match In_channel.with_open_bin path In_channel.input_all with
                  | exception Sys_error _ -> None
                  | text -> (
                      match Yojson.Safe.from_string text with
                      | exception Yojson.Json_error _ -> None
                      | json ->
                          Option.map (Older.document ~printed:`On_a_line ~path ~was:text) (Result.to_option (Older.read Layers.Stack.of_json ~convert:(Older.value Older.stack) json))))) ))
        workspace.starters;
    poked = Lwt_condition.create ();
    woken = Lwt_condition.create ();
    commands = Unhosted;
    stay = Chat_api.Stay.unseen;
    countdowns = Hashtbl.create 2;
    presence = Chat_api.Presence.away;
    minute = Option.value ~default:60. (Option.bind (Sys.getenv_opt "TEAIDE_CHAT_MINUTE") float_of_string_opt);
    turned = ref (-1, None);
    appearing = Hashtbl.create 2;
    handed = Hashtbl.create 2;
    questions = ref (-1, []);
    log;
    hub;
    project;
    folders =
      [
        (Filename.concat workspace.config "widgets", Personal);
        (List.fold_left Filename.concat project [ ".teaide"; "workspace"; "widgets" ], Project);
        (Filename.concat project "widgets", Project);
      ];
    own = Config_folder.opened workspace.config;
    provenances = Hashtbl.create 16;
    scanned = Unscanned;
    packs = (Filename.concat project "packs", Project_packs) :: List.map (fun folder -> (folder, Shipped_packs)) packs;
    packed = Hashtbl.create 4;
    teaide = hosted;
    brief = List.fold_left Filename.concat project [ ".teaide"; "brief.md" ];
    session;
    active = ref None;
    focused = Lwt_condition.create ();
    people = ref (`List []);
    thoughts = Thoughts.create ();
    entries = Hashtbl.create 8;
    titles = Hashtbl.create 8;
    reach = Hashtbl.create 8;
    lock = Lwt_mutex.create ();
    late = Hashtbl.create 4;
    refresh_rights = (fun () -> Lwt.return_unit);
    watchers = Hashtbl.create 4;
    watcher = ref 0;
    display;
    clocks = Hashtbl.create 4;
    rows = ref ((-1, Unscanned), []);
    digests = Hashtbl.create 64;
    viewer =
      lazy
        (Result.map
           (Interp.load ~budget:(Each 5_000_000) ~space:(Sessions.Settings.defaults ~project ~person:workspace.config).tuning.space.widget)
           (Result.map_error
              (fun report -> Protocol.Compile_failed { report })
              (compiled ~folder:workspace.compiled []
                 [
                   ("Action", Library.action);
                   ("Bus", Library.bus);
                   ("Widget", Library.widget);
                   ("Feed", Library.feed);
                   ("Auto", Library.auto);
                   ( "TeaideView",
                     let open Elm_source in
                     File.print
                       {
                         name = Module_name.known "TeaideView";
                         exposing = Only (Build.exposed_value "main", []);
                         doc = None;
                         imports =
                           [ Build.import "Auto"; Build.import ~alias:"Decode" "Json.Decode"; Build.import ~alias:"Encode" "Json.Encode"; Build.import "Live"; Build.import "Widget" ];
                         declarations =
                           [
                             Value
                               {
                                 doc = None;
                                 annotation =
                                   Some
                                     (Build.named ~qualifier:"Live" "Program"
                                        [
                                          Build.named ~qualifier:"Decode" "Value" [];
                                          Build.named ~qualifier:"Decode" "Value" [];
                                          Build.named ~qualifier:"Widget" "Widget" [ Build.named ~qualifier:"Decode" "Value" [] ];
                                        ]);
                                 name = Lower.known "main";
                                 arguments = [];
                                 body =
                                   Build.apply (Build.value "Live" "program")
                                     [
                                       Record
                                         [
                                           (Lower.known "init", Tuple (Build.value "Encode" "null", Build.value "Cmd" "none", None));
                                           ( Lower.known "update",
                                             Lambda (Build.bound "value", [ Anything ], Tuple (Build.variable "value", Build.value "Cmd" "none", None)) );
                                           (Lower.known "view", Build.value "Auto" "view");
                                           ( Lower.known "subscriptions",
                                             Lambda (Anything, [], Build.apply (Build.value "Live" "listen") [ String "teaide.view"; Build.variable "identity" ]) );
                                         ];
                                     ];
                               };
                           ];
                       } );
                 ]
                 ~entries:[ { Value.module_name = "TeaideView"; name = "main" } ])));
  }

let append t body = ignore (Log.append t.log ~session:t.session body)
let space (t : t) = (Sessions.Settings.defaults ~project:t.project ~person:t.workspace.config).tuning.space

let failure : [< Live.error ] -> Protocol.widget_failure = function
  | `Interp Interp.Budget_exhausted -> Budget_exhausted
  | `Interp (Interp.Crashed report) -> Crashed { report }
  | `Interp (Interp.Stuck report) -> Interpreter_stuck { report }
  | `Interp (Interp.Too_large report) -> Too_large { report }
  | `Undeclared (global : Value.global) -> Undeclared { module_name = global.module_name; name = global.name }
  | `Live report -> Misshaped { report }

(** The widget library's modules: those every widget gets, and those it gets when it imports them. *)
type shipped = { always : (string * string) list; imported : (string * string) list }

let shipped =
  {
    always = [ ("Action", Library.action); ("Bus", Library.bus); ("Widget", Library.widget); ("Feed", Library.feed); ("Auto", Library.auto) ];
    imported = [ ("GitHubKit", Library.github_kit); ("Desktop", Library.desktop); ("Layer", Layers.Library.layer); ("Chat", Library.chat); ("Bar", Library.bar); ("Room", Library.room) ];
  }

let device_module device =
  match String.split_on_char ' ' (Device.source device) with "module" :: name :: _ -> Some name | _ -> None

let builtins t =
  let devices = Device.Fetch :: t.teaide in
  (devices, List.map fst (shipped.always @ shipped.imported) @ List.filter_map device_module devices)

let devices t =
  let native, reserved = builtins t in
  native
  @ List.filter
      (fun device -> match device_module device with Some name -> not (List.mem name reserved) | None -> true)
      (Integration.Hub.devices t.hub)

let outlines t =
  let doubles =
    List.filter_map
      (fun (unconnected : Integration.Hub.unconnected) -> match unconnected.standing with Demo_double -> Some unconnected.module_name | No_calls -> None)
      (Integration.Hub.unconnected t.hub)
  in
  List.filter_map
    (function
      | Device.Hosted { name; _ } when List.mem name doubles -> None
      | Device.Api api when List.mem (Api.name api) doubles -> None
      | (Device.Hosted _ | Device.Api _) as device ->
          let source = Device.source device and heading = Integration.Typed.coders_heading in
          let rec at index =
            if index + String.length heading > String.length source then source
            else if String.sub source index (String.length heading) = heading then String.sub source 0 index
            else at (index + 1)
          in
          Some (String.trim (at 0))
      | _ -> None)
    (devices t)

let taken t =
  Integration.Hub.reserved
  @ List.map fst (shipped.always @ shipped.imported)
  @ List.concat_map
      (fun device ->
        Option.to_list (device_module device)
        @ (match device with Device.Hosted hosted -> [ hosted.name ] | Device.Api api -> [ Api.name api ] | _ -> []))
      (devices t)

let made t order =
  let present =
    List.concat_map
      (fun folder ->
        match Sys.readdir folder with
        | exception Sys_error _ -> []
        | names -> List.filter_map (Filename.chop_suffix_opt ~suffix:".elm") (Array.to_list names))
      (List.map fst t.folders)
  in
  Blueprint.written t.hub ~project:t.project ~layer:(Layer.personal ~config:t.workspace.config ~project:t.project) ~names:{ reserved = taken t; present } order

let make t order ~reply = Lwt.bind (made t order) (fun made ->
      reply
        (Result.fold
           ~ok:(fun widget -> Protocol.Info { info = Widget_created { widget } })
           ~error:(fun error -> Protocol.Problem { problem = Blueprint.problem error })
           made))
let rows t =
  let key = (Log.last t.log, t.scanned) in
  let here : Standing.here =
    { config = t.own; project = t.project; present = (fun path -> match Sys.file_exists path with true -> Present | false -> Absent) }
  in
  let standing (hosted : Rows.hosted) : Standing.t =
    match t.scanned with
    | Unscanned -> Here
    | Scanned names ->
        Standing.of_place here ~name:hosted.name (Option.fold ~none:Standing.Not_hosted ~some:(fun _ -> Standing.Hosted_here) (List.find_opt (String.equal hosted.name) names)) hosted.place
  in
  if fst !(t.rows) <> key then t.rows := (key, Rows.sources ~standing (Log.since t.log 0));
  snd !(t.rows)

let bus (t : t) name manifest = { rows = rows t; host = t; audience = Nobody; widget = Protocol.Widget_id name; manifest }

let cloud_question = function
  | `Sign_in how -> "sign this computer in to your TeaIDE account " ^ how
  | `Sign_out -> "sign this computer out of your TeaIDE account; it leaves your devices"
  | `Stop -> "stop signing this computer in to your TeaIDE account"
  | `Reopen -> "open the TeaIDE sign-in page in the browser again"
  | `Revoke (_, name) -> "remove the device “" ^ name ^ "” from your TeaIDE account; it stops working at once"
  | `Unpair (_, name) -> "unpair the device “" ^ name ^ "”; its open sessions close"

let data bus source =
  let present = lazy (Result.value ~default:[] (Derived.read (Derived.Lenient.list_of_json (fun json -> (json, Fed.present_of_json json))) !(bus.host.people))) in
  let owners_chat () =
    List.find_map
      (fun (_, (person : Fed.present)) ->
        match person.role with
        | Some "owner" -> Option.bind person.here (fun (place : Fed.place) -> Option.bind place.item (fun item -> Result.to_option (Team.Room.of_key item)))
        | Some _ | None -> None)
      (Lazy.force present)
  in
  let fed to_json value = Some (to_json value : Yojson.Basic.t :> Yojson.Safe.t) in
  let refusal error = (Fed.refused_to_json { error } :> Yojson.Safe.t) in
  let unseen_devices = "no right to see paired devices: app.json grants no \"devices\" in rights" in
  let cloud = Derived.Word.read cloud_feed_of_json source in
  match List.assoc_opt source bus.rows with
  | _
    when Manifest.feeds bus.manifest = No_feeds
         && Option.is_none cloud
         && (not (List.mem source [ "chat"; "chat.opened"; "people.here"; "people.agents"; "people.project"; "people.invites"; "people.secrets"; "phone.paired"; "phone.reach"; "phone.asked"; "clip.changed"; "audio.clips" ]))
         && (not (String.starts_with ~prefix:"mcp:" source))
         && (not (String.starts_with ~prefix:"room." source))
         && not (String.starts_with ~prefix:"bar.countdown:" source) ->
      Some (refusal ("no right to follow " ^ source ^ ": app.json grants no \"listen\": \"reads\" in rights.modules"))
  | _ when source = "people.here" && Manifest.people bus.manifest = No_people ->
      Some (refusal "no right to see who is here: app.json grants no \"people\" in rights")
  | _ when source = "people.agents" && Manifest.people bus.manifest = No_people ->
      Some (refusal "no right to see who is here: app.json grants no \"people\" in rights")
  | _ when source = "people.project" && Manifest.people bus.manifest = No_people ->
      Some (refusal "no right to see the project: app.json grants no \"people\" in rights")
  | _ when source = "people.project" ->
      let now = Unix.time () in
      fed Fed.project_to_json { project = Filename.basename bus.host.project; offset = int_of_float (now -. fst (Unix.mktime (Unix.gmtime now))) / 60 }
  | _ when source = "people.invites" && Manifest.people bus.manifest <> Invite_people ->
      Some (refusal "no right to list invite links: app.json grants no \"people\": \"invite\" in rights")
  | _ when source = "people.secrets" && Manifest.people bus.manifest <> Invite_people ->
      Some (refusal "no right to check an invite for secrets: app.json grants no \"people\": \"invite\" in rights")
  | _ when Option.is_some cloud && Manifest.account bus.manifest = No_account ->
      Some (refusal "no right to see the account: app.json grants no \"account\" in rights")
  | _ when List.mem_assoc source audio_sources -> (
      match (List.assoc source audio_sources, Manifest.audio bus.manifest) with
      | (`Recorder | `Clips), No_audio -> Some (refusal "no right to record or play sound: app.json grants no \"audio\": \"acts\" in rights.modules")
      | `Recorder, Records ->
          fed Clips.Wire.recorder_to_json (Clips.Wire.of_recorder bus.widget (Clips.Recorder.of_log bus.widget (Log.since bus.host.log 0)))
      | `Clips, Records ->
          fed (Jsonkit.Primitives.list_to_json Clips.Wire.clip_to_json)
            (List.map (Clips.Wire.of_clip bus.widget) (Option.fold ~none:[] ~some:Clips.Shelf.listed (Clips.Shelf.of_widget ~config:bus.host.workspace.config bus.widget))))
  | _ when source = "phone.reach" -> (
      match Manifest.devices bus.manifest with
      | No_devices -> Some (refusal unseen_devices)
      | See_devices | Pair_devices | Reach_devices ->
          let reach, origin = bus.host.workspace.reach () in
          fed Fed.reach_to_json
            {
              reach = Protocol.reach_name reach;
              origin;
              wifi =
                (match bus.host.workspace.wifi () with
                | Wifi_on origin -> { state = On; origin = Some origin; report = None }
                | Wifi_off origin -> { state = Off; origin = Some origin; report = None }
                | Wifi_unavailable report -> { state = Unavailable; origin = None; report = Some report });
            })
  | _ when cloud = Some Of_account ->
      fed Fed.account_to_json
        (let none : Fed.account =
           { state = Unconfigured; name = None; device = None; via = None; providers = None; sso = None; local = None; ended = None; report = None; code = None; way = None; until = None }
         in
         match bus.host.workspace.account () with
         | No_cloud -> none
         | Signed_out { offer; ended } ->
             let offered = match offer with Unread -> None | Offered offered -> Some offered in
             {
               none with
               state = Signed_out;
               providers = Option.map (fun (offered : offered) -> offered.providers) offered;
               sso = Option.map (fun (offered : offered) -> match offered.sso with Sso_offered -> "offered" | No_sso -> "none") offered;
               local = Option.map (fun (offered : offered) -> match offered.local with Local_offered -> "offered" | No_local -> "none") offered;
               ended = (match ended with Not_ended -> None | Expired -> Some "expired" | Failed _ -> Some "failed");
               report = (match ended with Failed report -> Some report | Not_ended | Expired -> None);
             }
         | Signing_in { code; way; until } -> { none with state = Signing_in; code = Some code; way = Some way; until = Some (Duration.to_ms (Duration.of_seconds until)) }
         | Signed_in { name; device; via } -> { none with state = Signed_in; name = Some name; device = Some device; via = Some via })
  | _ when cloud = Some Of_owner -> fed Fed.owner_to_json { name = bus.host.workspace.owner () }
  | _ when cloud = Some Of_company ->
      fed
        (Jsonkit.Primitives.option_to_json Derived.Foreign.to_json)
        (Option.map (fun standing -> Derived.Foreign.taken (Cloud_wire.Company.standing_to_json standing)) (bus.host.workspace.company ()))
  | _ when cloud = Some Of_devices ->
      fed (Jsonkit.Primitives.list_to_json Fed.device_to_json)
        (List.map
           (fun (enrolled : enrolled) : Fed.device ->
             {
               device = enrolled.device;
               name = enrolled.name;
               kind = (match enrolled.here with This_device -> This | Elsewhere -> Cloud);
               form = (match enrolled.form with Phone -> Phone | Mac -> Mac | Computer -> Computer | Unrecorded -> Unknown);
             })
           (let here, elsewhere = List.partition (fun (enrolled : enrolled) -> enrolled.here = This_device) (bus.host.workspace.enrolled ()) in
            here @ elsewhere)
        @
        match Manifest.devices bus.manifest with
        | No_devices -> []
        | See_devices | Pair_devices | Reach_devices ->
            List.map
              (fun ({ device = Protocol.Device_id device; name } : paired) : Fed.device -> { device; name; kind = Paired; form = Phone })
              (bus.host.workspace.paired ()))
  | _ when cloud = Some Of_waiting ->
      let seen = Log.last bus.host.log in
      if fst !(bus.host.questions) <> seen then
        bus.host.questions :=
          ( seen,
            let events = Log.since bus.host.log 0 in
            let answered = List.filter_map (fun (event : Protocol.event) -> match event.body with Consent_answered { consent; _ } -> Some consent | _ -> None) events in
            List.filter_map
              (fun (event : Protocol.event) ->
                match event.body with
                | Consent_asked { consent; asker = For_widget widget; call = Teagent_question { question }; _ } when not (List.mem consent answered) -> Some (widget, question)
                | _ -> None)
              events );
      let calls =
        (`Sign_out :: List.map (fun (enrolled : enrolled) -> `Revoke (enrolled.device, enrolled.name)) (bus.host.workspace.enrolled ()))
        @ List.map (fun ({ device = Protocol.Device_id device; name } : paired) -> `Unpair (device, name)) (bus.host.workspace.paired ())
      in
      fed (Jsonkit.Primitives.list_to_json Fed.waiting_to_json)
        (List.filter_map
           (function
             | widget, question when widget = bus.widget -> (
                 match List.find_opt (fun call -> String.equal (cloud_question call) question) calls with
                 | Some `Sign_out -> Some ({ call = Sign_out; device = None } : Fed.waiting)
                 | Some (`Revoke (device, _) | `Unpair (device, _)) -> Some { call = Revoke; device = Some device }
                 | None when String.starts_with ~prefix:(cloud_question (`Sign_in "")) question -> Some { call = Sign_in; device = None }
                 | None when String.equal (cloud_question `Stop) question -> Some { call = Sign_in; device = None }
                 | None -> None)
             | _ -> None)
           (snd !(bus.host.questions)))
  | _ when source = "people.invites" ->
      fed (Jsonkit.Primitives.list_to_json Fed.invited_to_json)
        (List.map
           (fun (invited : invited) : Fed.invited ->
             {
               invite = invited.invite;
               name = invited.name;
               role = Protocol.team_role_name invited.role;
               expires = invited.expires;
               scope = Foreign (Protocol.invite_scope_to_json invited.scope);
               company = invited.company;
               by = invited.by;
             })
           (bus.host.workspace.invites ()))
  | _ when source = "phone.asked" -> (
      match Manifest.devices bus.manifest with
      | Pair_devices | Reach_devices ->
          fed (Jsonkit.Primitives.list_to_json Fed.asked_to_json)
            (List.map (fun ({ pairing; name; code; expires } : Protocol.phone_ask) : Fed.asked -> { pairing; name; code; expires }) (bus.host.workspace.asks ()))
      | No_devices | See_devices -> Some (refusal "no right to see the codes phones asked for: app.json rights \"devices\": \"pair\", then the person's Allow"))
  | _ when source = "phone.paired" -> (
      match Manifest.devices bus.manifest with
      | No_devices -> Some (refusal unseen_devices)
      | See_devices | Pair_devices | Reach_devices ->
          fed (Jsonkit.Primitives.list_to_json Fed.paired_to_json)
            (List.map (fun ({ device = Protocol.Device_id device; name } : paired) : Fed.paired -> { device; name }) (bus.host.workspace.paired ())))
  | _ when source = "people.secrets" ->
      let found scope = List.map (fun found -> Derived.Foreign.Foreign (Protocol.secret_found_to_json found)) (bus.host.workspace.secrets scope) in
      fed Fed.secrets_to_json
        {
          chat = Option.map Team.Room.to_key (owners_chat ());
          this_chat = Option.fold ~none:[] ~some:(fun room -> found (Team.Invite.Scope.Chat room)) (owners_chat ());
          project = found Team.Invite.Scope.Project;
        }
  | _ when source = "people.agents" ->
      let chat = owners_chat () in
      fed (Jsonkit.Primitives.list_to_json Fed.agent_to_json)
        (List.map
           (fun (agent : Team.Crew.t) : Fed.agent ->
             let colour, mark =
               Option.fold ~none:("gray", None)
                 ~some:(function
                   | Team.Crew.Anthropic -> ("cyan", Some "claude") | Openai -> ("green", Some "openai") | Alibaba -> ("purple", Some "qwen"))
                 agent.brand
             in
             { name = agent.name; model = agent.model; colour; mark })
           (Option.fold ~none:[] ~some:bus.host.workspace.agents chat))
  | _ when source = "teaide.active_file" -> Some (Fed.active_to_json { path = !(bus.host.active) } :> Yojson.Safe.t)
  | _ when source = "people" || source = "people.here" ->
      let members = bus.host.workspace.members () in
      Some
        (`List
          (List.map
             (fun (json, (person : Fed.present)) ->
               let owner = person.role = Some "owner" in
               let rostered =
                 if owner then List.nth_opt members 0 else Option.bind person.name (fun name -> List.find_opt (fun (member : member) -> member.name = name) members)
               in
               Derived.merged ~own:[ "role"; "handle"; "owner" ]
                 (Fed.rostered_to_json
                    {
                      owner;
                      role = Option.fold ~none:"guest" ~some:(fun (member : member) -> Protocol.team_role_name member.role) rostered;
                      handle = Option.fold ~none:"" ~some:(fun (member : member) -> member.handle) rostered;
                    })
                 (json : Yojson.Basic.t :> Yojson.Safe.t))
             (Lazy.force present)))
  | _ when source = "members" ->
      fed (Jsonkit.Primitives.list_to_json Fed.member_to_json)
        (List.map
           (fun (member : member) : Fed.member -> { handle = member.handle; name = member.name; role = Protocol.team_role_name member.role; rights = member.rights })
           (bus.host.workspace.members ()))
  | _ when source = "thinking" -> Some (Thoughts.to_json bus.host.thoughts)
  | _ when source = "chat" ->
      Some
        (match Manifest.chat bus.manifest with
        | In_chats { section = { listening = Listening { events = first, rest; reading }; _ }; _ } ->
            let host = bus.host in
            if fst !(host.turned) <> Log.last host.log then host.turned := (Log.last host.log, Chat_api.Activity.newest (Log.since host.log 0));
            let at = Unix.gettimeofday () in
            Chat_api.Activity.fed reading (first :: rest)
              { chat = Chat_api.Presence.chat host.presence; minutes = Chat_api.Presence.minutes host.presence ~at ~minute:host.minute; turn = snd !(host.turned) }
        | In_chats { section = { listening = Deaf; _ }; _ } | Not_in_chats ->
            refusal "no access to chats: the person has not let this widget into their chats (app.json chat.listens, then their Allow)")
  | _ when List.mem source [ "browser.pinned"; "browser.pin_resolved"; "browser.driven"; "bar.placed"; "device.asked"; "device.declined"; "question.arranged" ] ->
      Some (`List (List.filter_map (fun event -> if Protocol.event_kind event = source then Some (Protocol.event_to_json event) else None) (Log.since bus.host.log 0)))
  | _ when String.starts_with ~prefix:"room." source ->
      Some
        (match Manifest.chat bus.manifest with
        | In_chats { section = { listening = Listening { reading = Words; _ }; _ }; _ } ->
            `List (List.filter_map (fun event -> if Protocol.event_kind event = source then Some (Protocol.event_to_json event) else None) (Log.since bus.host.log 0))
        | In_chats { section = { listening = Listening { reading = Blind; _ } | Deaf; _ }; _ } | Not_in_chats ->
            refusal "no right to follow rooms: app.json chat.reads \"words\", then the person's Allow")
  | _ when String.starts_with ~prefix:"bar.countdown:" source ->
      let (Protocol.Widget_id name) = bus.widget and host = bus.host in
      Some
        (match (Manifest.chat bus.manifest, String.split_on_char ':' source) with
        | In_chats { bar = Bar { time = Active_time; _ }; _ }, [ _; _; seconds ] ->
            Option.fold
              ~none:(refusal "a countdown is bar.countdown:<round>:<seconds>")
              ~some:(fun seconds ->
                let at = Unix.gettimeofday () in
                let from =
                  match Hashtbl.find_opt host.countdowns name with
                  | Some running when running.named = source -> running.from
                  | Some _ | None ->
                      let from = Chat_api.Stay.spent host.stay ~at in
                      Hashtbl.replace host.countdowns name { named = source; from };
                      from
                in
                Chat_api.Stay.countdown_to_json (Chat_api.Stay.countdown host.stay ~from ~seconds:(float_of_int seconds *. host.minute /. 60.) ~at))
              (int_of_string_opt seconds)
        | In_chats _, _ | Not_in_chats, _ ->
            refusal "no right to know how long the person is in TeaIDE: app.json bar.knows \"time.active\", then the person's Allow")
  | _ when source = "chat.opened" ->
      let (Protocol.Widget_id name) = bus.widget in
      Some
        (Option.value ~default:`Null
           (Option.bind (Hashtbl.find_opt bus.host.handed name) (fun subject ->
                match Manifest.chat bus.manifest with
                | In_chats { section; _ } when List.exists (fun (opener : Apps.App.Chat.opener) -> opener.subject = Chat_api.Subject.kind subject) section.opens ->
                    Some (Protocol.chat_subject_to_json subject :> Yojson.Safe.t)
                | In_chats _ | Not_in_chats -> None)))
  | _ when source = "workspace.context" ->
      let (Protocol.Widget_id name) = bus.widget in
      Option.map
        (fun (_, stacked) -> !stacked.context)
        (match List.find_opt (fun (_, stacked) -> Option.map Layers.Stack.surface !stacked.found = Some name) bus.host.stacked with
        | Some found -> Some found
        | None ->
            Option.fold ~none:(List.nth_opt bus.host.stacked 0)
              ~some:(fun pack -> List.find_opt (fun ((starter, viewer), _) -> starter = pack && viewer = Layers.Stack.Owner) bus.host.stacked)
              (Hashtbl.find_opt bus.host.packed name))
  | Some rows -> Some rows
  | None -> List.assoc_opt source (Integration.Hub.read bus.host.hub [ source ])

let tool_wording hub (widget : Consent.widget) (bound : Integration.Hub.bound) =
  Result.fold ~error:(fun _ -> Consent.From_call)
    ~ok:(fun (reach : Integration.Hub.reach) ->
      Consent.Worded (Consent.tool_said ~who:widget.title ~app:reach.title ~tool:bound.tool ~about:reach.tool.about))
    (Integration.Hub.tool hub ~integration:bound.integration ~tool:bound.tool)

let called ?question log ~session widget ~wording ~asked (bound : Integration.Hub.bound) =
  match bound.access with
  | Reads -> bound.run ()
  | Changes ->
      Lwt.map
        (function Ok result -> result | Error `Declined -> Error (Device.refused ~name:(bound.integration ^ "." ^ bound.tool) "declined"))
        (Consent.widget_gated ?question log ~session widget ~wording (asked (Protocol.Integration_call { integration = bound.integration; tool = bound.tool; arguments = bound.arguments })) bound.run)

let ran bus program task =
  let question = match bus.audience with Probe { question; _ } -> Some question | Nobody | Person _ -> None in
  let devices = devices bus.host and untrusted = List.map (fun call -> Handler.Answers call) (Integration.Hub.untrusted bus.host.hub) in
  let commanded ~name argument =
    let json = match snd (Value.plain argument) with Value.V_json json -> json | plain -> Wire.json plain in
    match (name, Protocol.command_parsed json) with
    | "cloud.revoke", Ok (Cloud_revoke { device })
      when List.mem (Manifest.devices bus.manifest) [ Pair_devices; Reach_devices ]
           && List.exists (fun ({ device = Protocol.Device_id id; _ } : paired) -> String.equal id device) (bus.host.workspace.paired ()) ->
        `Command (Protocol.Device_revoke { device = Protocol.Device_id device })
    | _ ->
        Option.fold (Mcp_api.Call.of_call name) ~none:`Other ~some:(fun call ->
            Option.fold ~none:`Malformed ~some:(fun command -> `Command command) (Mcp_api.Call.command call json))
  in
  let asking : Consent.widget =
    let (Protocol.Widget_id name) = bus.widget in
    {
      widget = bus.widget;
      title =
        Option.value ~default:(Option.value ~default:(Layer.worded name) (Hashtbl.find_opt bus.host.titles name))
          (match Hashtbl.find_opt bus.host.entries name with
          | Some { built = Running { view = Current drawn | Behind drawn; _ }; _ } -> (
              match (drawn.looks.shape, drawn.value) with
              | Screen_shape { title }, _ -> Some title
              | ( Card_shape,
                  V_constr
                    {
                      constructor = { module_name = "Widget"; name = "Stack" };
                      arguments =
                        [ V_constr { constructor = { name = "Column"; _ }; _ }; V_list (V_constr { constructor = { name = "Label"; _ }; arguments = [ V_string title ] } :: _) ];
                    } )
                when String.trim title <> "" ->
                  Some title
              | Card_shape, _ -> None)
          | Some _ | None -> None);
      provenance = Option.value ~default:Consent.Foreign (Hashtbl.find_opt bus.host.provenances name);
      cause =
        (match bus.audience with
        | Nobody | Probe _ -> Unattended
        | Person { by; control; _ } ->
            Input
              {
                by;
                control;
                hand =
                  (match List.find_opt (fun (member : member) -> member.handle = by.person) (bus.host.workspace.members ()) with
                  | Some member when List.mem "steer" member.rights -> Steers
                  | Some _ | None -> Looks);
              });
    }
  in
  let get = "fetch.get" and post = "fetch.post" and load = "media.load" in
  let answered manifest ~name argument sources =
    let unknown () = Lwt.return_error (Value.V_string ("unknown_source:" ^ name)) in
    let unattended () =
      (match bus.audience with Probe { needs_person; _ } -> needs_person () | Nobody | Person _ -> ());
      Lwt.return_error (Value.V_string "unattended")
    in
    let asked = Consent.steering ~untrusted sources in
    match commanded ~name argument with
    | `Command command -> (
        match bus.audience with
        | Nobody | Probe _ -> unattended ()
        | Person { runs; _ } ->
            Lwt.map
              (Result.fold
                 ~ok:(fun replies ->
                   Ok
                     (Value.V_json
                        (`List
                           (List.map Protocol.reply_to_json replies))))
                 ~error:(fun problem -> Error (Value.V_string (Protocol.problem_name problem))))
              (runs command))
    | `Malformed -> Lwt.return_error (Value.V_string "malformed")
    | `Other ->
    if String.starts_with ~prefix:"listen." name then
      Option.fold ~none:(unknown ()) ~some:(fun json -> Lwt.return_ok (Value.V_json json))
        (data bus (String.sub name 7 (String.length name - 7)))
    else if name = "teaide.open_file" then
      let opening = match snd (Value.plain argument) with Value.V_json json -> Result.to_option (Derived.read Fed.opening_of_json json) | _ -> None in
      let changes (opening : Fed.opening) =
        match (opening.changes, opening.commit) with
        | None, None -> Some None
        | Some "head", None -> Some (Some Protocol.Head)
        | Some "index", None -> Some (Some Protocol.Index)
        | None, Some hash -> Some (Some (Protocol.Commit { hash }))
        | _ -> None
      in
      Option.fold
        ~none:(Lwt.return_error (Value.V_string "malformed"))
        ~some:(fun ((opening : Fed.opening), changes) ->
          match bus.audience with
          | Nobody | Probe _ -> unattended ()
          | Person { reply; _ } ->
              Lwt.map
                (fun () -> Ok (Value.V_json (Fed.opened_to_json { path = opening.path } :> Yojson.Safe.t)))
                (reply (Protocol.Editor_open { path = opening.path; line = opening.line; column = opening.column; changes })))
        (Option.bind opening (fun opening -> Option.map (fun changes -> (opening, changes)) (changes opening)))
    else if name = "schemes.list" || name = "schemes.read" then
      let field key = match snd (Value.plain argument) with Value.V_record fields -> Option.bind (List.assoc_opt key fields) (function Value.V_string text -> Some text | _ -> None) | _ -> None in
      Option.fold
        ~none:(Lwt.return_error (Value.V_string "malformed"))
        ~some:(fun (scheme, path) ->
          Lwt.map
            (fun (response : Scheme.response) ->
              match (response, name) with
              | Listing entries, "schemes.list" ->
                  Ok
                    (Value.V_list
                       (List.map
                          (fun ({ name; kind; size } : Scheme.entry) ->
                            Value.V_record
                              [
                                ("kind", V_constr { constructor = { module_name = "Scheme"; name = (match kind with File -> "File" | Folder -> "Folder") }; arguments = [] });
                                ("name", V_string name);
                                ("size", V_number (Float.of_int size));
                              ])
                          entries))
              | Contents { text; _ }, "schemes.read" -> Ok (Value.V_string text)
              | Missing path, _ -> Error (Value.V_string ("missing: " ^ path))
              | Refused why, _ -> Error (Value.V_string ("refused: " ^ why))
              | Unavailable why, _ -> Error (Value.V_string ("offline: " ^ why))
              | (Listing _ | Contents _ | Done | Found _ | Ran _ | Cut _ | Stated _ | Unsupported), _ -> Error (Value.V_string ("refused: " ^ scheme ^ ": does not answer that")))
            (Servers.Mounts.answered (Servers.Core.mounts bus.host.core) ~name:scheme ~caller:(let (Protocol.Widget_id widget) = bus.widget in Named ("widget " ^ widget))
               (if name = "schemes.list" then Scheme.List path else Scheme.Read path)))
        (Option.bind (field "scheme") (fun scheme -> Option.map (fun path -> (scheme, path)) (field "path")))
    else if List.mem_assoc name audio_calls then
      let host = bus.host in
      let recorder () = Clips.Recorder.of_log bus.widget (Log.since host.log 0) in
      match (List.assoc name audio_calls, bus.audience, recorder ()) with
      | _, Nobody, _ -> unattended ()
      | _, _, _ when Manifest.audio bus.manifest = No_audio -> Lwt.return_error (Value.V_string "the manifest does not grant audio")
      | _, Probe _, _ -> unattended ()
      | `Record, Person _, state -> (
          let ask () =
            Lwt.map
              (function Device.Agrees -> Ok Value.V_unit | Device.Declines -> Error (Value.V_string "declined"))
              (Consent.widget_ask ?question host.log ~session:host.session asking ~wording:From_call
                 (Plain (Microphone_call { clip = Clips.Clip.Id.to_protocol (Clips.Clip.Id.fresh ()) })))
          in
          match state with
          | Asking _ -> Lwt.return_error (Value.V_string "busy")
          | Recording clip -> (
              match Clips.Takes.abandoned host.log ~session:host.session bus.widget clip with
              | `Live -> Lwt.return_error (Value.V_string "busy")
              | `Abandoned -> ask ())
          | Idle | Opening _ | Stopped _ | Denied _ | Unavailable _ -> ask ())
      | `Stop, Person _, Recording clip ->
          append host (Clip_changed { widget = bus.widget; clip = Clips.Clip.Id.to_protocol clip; change = Clip_stopping });
          Lwt.return_ok Value.V_unit
      | `Stop, Person _, (Idle | Asking _ | Opening _ | Stopped _ | Denied _ | Unavailable _) -> Lwt.return_error (Value.V_string "missing")
      | `Delete, Person _, _ ->
          Lwt.return
            (match
               ( Option.bind
                   (match snd (Value.plain argument) with Value.V_json json -> Result.to_option (Derived.read Fed.deleting_of_json json) | _ -> None)
                   (fun (deleting : Fed.deleting) -> Clips.Clip.Id.of_string deleting.clip),
                 Clips.Shelf.of_widget ~config:host.workspace.config bus.widget )
             with
            | Some clip, Some shelf when List.exists (fun (kept : Clips.Clip.t) -> Clips.Clip.Id.equal kept.id clip) (Clips.Shelf.listed shelf) ->
                Result.fold
                  ~ok:(fun () ->
                    append host (Clip_changed { widget = bus.widget; clip = Clips.Clip.Id.to_protocol clip; change = Clip_deleted });
                    Ok Value.V_unit)
                  ~error:(fun (`Shelf report) -> Error (Value.V_string report))
                  (Clips.Shelf.removed shelf clip)
            | Some _, Some _ | None, _ | _, None -> Error (Value.V_string "missing"))
    else if String.equal name get || String.equal name post then Device.fetched ~hosts:(Manifest.hosts manifest) ~name argument
    else if String.equal name load then
      match snd (Value.plain argument) with
      | V_string url ->
          Result.fold
            ~ok:(fun remote ->
              let address = Clips.Remote.address bus.widget remote in
              Lwt.map
                (fun () -> Ok (Value.V_string address))
                (match bus.audience with
                | Person { reply; _ } -> reply (Protocol.Info { info = Media_loaded { widget = bus.widget; address } })
                | Nobody | Probe _ -> Lwt.return_unit))
            ~error:(function
              | `Not_granted _ -> Lwt.return_error (Value.V_string "not_granted")
              | `Unreachable report -> Lwt.return_error (Value.V_string report))
            (Clips.Remote.granted ~hosts:(Manifest.hosts manifest) url)
      | _ -> Lwt.return_error (Value.V_string "malformed")
    else if name = "teaide.create_widget" then
      Option.fold ~none:(Lwt.return_error (Value.V_string "malformed"))
        ~some:(fun order ->
          Lwt.map
            (Result.fold
               ~ok:(fun (Protocol.Widget_id widget) -> Ok (Value.V_json (Fed.made_to_json { widget } :> Yojson.Safe.t)))
               ~error:(fun error -> Error (Value.V_string (Protocol.problem_name (Blueprint.problem error)))))
            (made bus.host order))
        (Option.map
           (fun (ordered : Fed.ordered) ->
             Blueprint.tool ~name:ordered.name ~integration:ordered.integration ~tool:ordered.tool
               (Option.fold ~none:`Null ~some:Derived.Foreign.given ordered.arguments))
           (match snd (Value.plain argument) with Value.V_json json -> Result.to_option (Derived.read Fed.ordered_of_json json) | _ -> None))
    else
      match (Integration.Hub.bound bus.host.hub ~name argument, String.split_on_char '.' name) with
      | Some bound, _ -> (
          let contained (order : Terminal_call.order) () =
            Terminal_call.run bus.host.log ~session:bus.host.session ~widget:bus.widget ~project:bus.host.project
              (Consent.reach (Integration_call { integration = bound.integration; tool = bound.tool; arguments = bound.arguments }))
              order
          in
          match Terminal_call.of_bound ~project:bus.host.project bound with
          | Passed -> called ?question bus.host.log ~session:bus.host.session asking ~wording:(tool_wording bus.host.hub asking bound) ~asked bound
          | Typed call ->
              let command = Project_command.command call in
              Lwt.map
                (function Ok result -> result | Error `Declined -> Error (Device.refused ~name "declined"))
                (Consent.widget_gated ?question bus.host.log ~session:bus.host.session asking ~wording:From_call (asked (Project_command.consent call)) (fun () ->
                     Terminal_call.run bus.host.log ~session:bus.host.session ~widget:bus.widget ~project:bus.host.project (Project_command.reach command)
                       { command = Project_command.script call; seconds = Project_command.seconds command; answer = Typed call }))
          | Refused why -> Lwt.return_error (Device.refused ~name why)
          | Contained order -> called ?question bus.host.log ~session:bus.host.session asking ~wording:(tool_wording bus.host.hub asking bound) ~asked { bound with run = contained order }
          | Task { name = task; seconds } ->
              called ?question bus.host.log ~session:bus.host.session asking ~wording:(tool_wording bus.host.hub asking bound) ~asked
                {
                  bound with
                  run =
                    (fun () ->
                      Lwt.bind (Integration.Hub.call bus.host.hub ~integration:"terminal" ~tool:"list_tasks" Derived.no_fields) (fun listed ->
                          Option.fold
                            ~none:(Lwt.return_error (Value.V_string ("no task " ^ task)))
                            ~some:(fun command -> contained { command; seconds; answer = Ran } ())
                            (Option.bind (Result.to_option listed) (fun json ->
                                 Option.bind (Result.to_option (Derived.read Fed.tasks_of_json json)) (fun (listed : Fed.tasks) ->
                                     List.find_map (fun (named : Fed.task) -> if named.name = task then Some named.command else None) listed.tasks)))));
                })
      | None, [ "integration"; ("set" | "connect") as tool ] ->
          Lwt.map
            (function Ok result -> result | Error `Declined -> Error (Device.refused ~name "declined"))
            (Consent.widget_gated ?question bus.host.log ~session:bus.host.session asking ~wording:From_call
               (asked (Integration_call { integration = "integration"; tool; arguments = Wire.json (snd (Value.plain argument)) }))
               (fun () -> Option.value ~default:(unknown ()) (Integration.Hub.answer bus.host.hub ~name argument)))
      | None, _ -> Option.value ~default:(unknown ()) (Integration.Hub.answer bus.host.hub ~name argument)
  in
  let for_manifest manifest =
    Manifest.ceiled manifest devices
      (Handler.booted ~untrusted Handler.Boot.standard
         ~class_of:(fun tool ->
           match tool with
           | Call { name; argument } when Option.is_some (Integration.Hub.bound bus.host.hub ~name argument) -> Value.Pure
           | Call { name; argument } -> (
               let roles : Protocol.team_role -> string = function
                 | Role_guest -> "Watch (sees, writes nothing)"
                 | Role_member -> "Comment"
                 | Role_builder -> "Drive the agents"
                 | Role_approver -> "Run and approve (allows what runs or leaves this computer, and invites)"
               in
               let asked question = Value.Irreversible { question; declined = Value.V_string "declined" } in
               match commanded ~name argument with
               | `Command (Person_invite { name = person; role; hours; scope; audience }) ->
                   asked
                     (Printf.sprintf "make an invite link for %s to come into %s as %s, for %d hours%s" person
                        (match scope with Some (Scope_chat { chat }) -> "the chat " ^ chat | Some Scope_project | None -> "this project")
                        (roles (Option.value ~default:Protocol.Role_member role))
                        (Option.value ~default:72 hours)
                        (match audience with
                        | Some Audience_anyone -> "; anyone who has the link can open it"
                        | Some Audience_company -> "; only people of your company can open it"
                        | None -> ""))
               | `Command (Invite_revoke { invite }) -> asked ("revoke the invite link " ^ invite ^ ", which then admits nobody")
               | `Command (Device_pair _) -> asked "pair a new phone or tablet with this computer: it gets your rights here"
               | `Command (Protocol.Device_revoke { device = Protocol.Device_id device }) ->
                   asked
                     (cloud_question
                        (`Unpair
                           ( device,
                             Option.fold ~none:device
                               ~some:(fun (paired : paired) -> paired.name)
                               (List.find_opt (fun ({ device = Protocol.Device_id paired; _ } : paired) -> String.equal paired device) (bus.host.workspace.paired ())) )))
               | `Command (Push_test { device = Device_id device }) -> asked ("send a test notification to the device " ^ device)
               | `Command (Cloud_sign_in { way = Cloud_with { provider } }) -> asked (cloud_question (`Sign_in ("with " ^ provider)))
               | `Command (Cloud_sign_in { way = Cloud_at_work { email } }) -> asked (cloud_question (`Sign_in ("with the company sign-in of " ^ email)))
               | `Command (Cloud_sign_in { way = Cloud_by_name { name } }) -> asked (cloud_question (`Sign_in ("as " ^ name)))
               | `Command Cloud_sign_in_stop -> asked (cloud_question `Stop)
               | `Command Cloud_sign_in_reopen -> asked (cloud_question `Reopen)
               | `Command Cloud_sign_out -> asked (cloud_question `Sign_out)
               | `Command (Cloud_revoke { device }) ->
                   asked
                     (cloud_question
                        (`Revoke
                           ( device,
                             Option.fold ~none:device
                               ~some:(fun (enrolled : enrolled) -> enrolled.name)
                               (List.find_opt (fun (enrolled : enrolled) -> String.equal enrolled.device device) (bus.host.workspace.enrolled ())) )))
               | `Command command -> (
                   match (Handler.class_of devices tool, Option.map (fun (call : Mcp_api.Call.t) -> call.reach) (Mcp_api.Call.of_call name)) with
                   | declared, (None | Some (Reads | Shows)) | (Value.Pure | Staged | Contained | Egress _ as declared), Some Changes -> declared
                   | Value.Irreversible _, Some Changes ->
                       asked
                         (Mcp_api.Said.command
                            ~agent:(fun conversation key ->
                              Option.fold ~none:key
                                ~some:(fun (agent : Protocol.room_agent) ->
                                  match (agent.host, bus.audience) with
                                  | Some _, Person { by; _ } when by.person = agent.owner.person -> "your " ^ agent.name
                                  | Some _, (Person _ | Nobody | Probe _) -> agent.owner.name ^ "’s " ^ agent.name
                                  | None, (Person _ | Nobody | Probe _) -> agent.name)
                                (List.find_map
                                   (fun (event : Protocol.event) ->
                                     match event.body with
                                     | Room_joined { conversation = joined; agent }
                                       when Option.fold ~none:true ~some:(( = ) joined) conversation
                                            && (agent.key = key || String.lowercase_ascii agent.name = String.lowercase_ascii key) ->
                                         Some agent
                                     | _ -> None)
                                   (Log.since bus.host.log 0)))
                            command
                         ^ "\n"
                         ^ Mcp_api.Said.details (Protocol.command_payload command)))
               | `Malformed | `Other -> Handler.class_of devices tool)
           | _ -> Handler.class_of devices tool)
         ~rules:(fun _ _ -> Handler.Allow)
         ~person:(fun requested ->
           match requested with
           | Plain text when String.starts_with ~prefix:"teaide:" text -> Lwt.return Device.Agrees
           | Plain _ | Steered _ -> (
               match Consent.answerer asking.provenance asking.cause (Consent.teagent requested) with
               | Person _ -> Lwt.return Device.Agrees
               | Card -> Consent.widget_ask ?question bus.host.log ~session:bus.host.session asking ~wording:From_call (Consent.teagent requested)))
         ~journal:Fun.id
         {
           perform =
             (fun tool sources () ->
               match tool with
               | Call { name; argument } -> Lwt.map (fun result -> Handler.Performed (result, ())) (answered manifest ~name argument sources)
               | Open _ | Duplicate _ -> Lwt.return (Handler.Performed (Ok Value.V_unit, ()))
               | Read _ | Write _ | Edit _ | Grep _ | Shell _ | Run _ | Enter _ | Leave | Merge _ | Send _ | Receive _ -> Lwt.return Handler.Blocked);
         })
  in
  let ordinary = for_manifest bus.manifest in
  let handler =
    {
      Handler.perform =
        (fun tool sources state ->
          let run () = ordinary.perform tool sources state in
          match tool with
          | Value.Call { name; argument } when String.equal name get || String.equal name load ->
              let requested =
                match snd (Value.plain argument) with
                | V_string url -> Manifest.requesting_host bus.manifest url
                | _ -> None
              in
              (match requested with
              | None -> run ()
              | Some (host, manifest) -> (
                  let destination = Capability.Network.Host.to_string host in
                  let requested =
                    Consent.steering ~untrusted sources
                      (Teagent_question { question = "Fetch data from " ^ destination })
                  in
                  let wording =
                    Consent.Worded
                      (match (asking.cause, List.nth_opt (bus.host.workspace.members ()) 0) with
                      | Input { by; _ }, Some (owner : member) when not (String.equal owner.handle by.person) ->
                          by.name ^ " pressed " ^ asking.title ^ ": allow it to fetch data from " ^ destination ^ "?"
                      | (Input _ | Unattended), (Some _ | None) -> "Allow " ^ asking.title ^ " to fetch data from " ^ destination ^ "?")
                  in
                  let reached () = (for_manifest manifest).perform tool sources state in
                  match bus.audience with
                  | Nobody -> Option.fold ~none:run ~some:(fun () -> reached) (Consent.widget_remembered bus.host.log asking requested) ()
                  | Person _ | Probe _ ->
                      Lwt.bind
                        (Consent.widget_gated ?question bus.host.log ~session:bus.host.session asking ~wording requested reached)
                        (function
                        | Ok outcome -> Lwt.return outcome
                        | Error `Declined ->
                            (match Handler.class_of devices tool with
                            | Value.Egress { declined } -> Lwt.return (Handler.Performed (declined, state))
                            | _ -> run ()))))
          | _ -> run ());
    }
  in
  Lwt.map
    (fun (outcome, ()) ->
      match (outcome : Handler.outcome) with
      | Finished (Ok message) -> Ok message
      | Finished (Error (`Interp error)) -> Error (failure (`Interp error))
      | Finished (Error (`Failed _)) -> Error Protocol.Task_failed
      | Finished (Error `Exhausted) -> Error Protocol.Calls_exhausted
      | Stopped _ -> Error Protocol.Call_blocked
      | Reached _ -> Error Protocol.Hole_reached)
    (Handler.interpret (Kernel.Process.of_table Kernel.Table.empty) handler program () task)

let failure_code : Protocol.widget_failure -> string = function
  | Compile_failed _ -> "compile_failed"
  | Name_taken -> "name_taken"
  | Budget_exhausted -> "budget_exhausted"
  | Crashed _ -> "crashed"
  | Interpreter_stuck _ -> "interpreter_stuck"
  | Too_large _ -> "too_large"
  | Undeclared { module_name; name } -> "undeclared " ^ module_name ^ "." ^ name
  | Misshaped _ -> "misshaped"
  | Task_failed -> "task_failed"
  | Calls_exhausted -> "calls_exhausted"
  | Call_blocked -> "call_blocked"
  | Hole_reached -> "hole_reached"
  | Endless_commands -> "endless_commands"
  | Restless_subscriptions -> "restless_subscriptions"
  | App_unreadable _ -> "app_unreadable"
  | Right_missing { module_name; _ } -> "right_missing " ^ module_name
  | Integration_off { module_name; _ } -> "integration_off " ^ module_name
  | Integration_failed { module_name; _ } -> "integration_failed " ^ module_name
  | Integration_held { module_name; _ } -> "integration_held " ^ module_name

let displayed value =
  let all carried items = List.fold_right (fun item kept -> Result.bind kept (fun kept -> Result.map (fun item -> item :: kept) (carried item))) items (Ok []) in
  let rec carried (value : Value.t) : (Value.t, Protocol.widget_failure) result =
    match value with
    | V_constr { constructor = { module_name = "Widget"; name = "Drawing" } as constructor; arguments = [ canvas ] } ->
        Result.map_error
          (fun report -> Protocol.Misshaped { report })
          (Result.map (fun canvas -> Value.V_constr { constructor; arguments = [ V_json (Canvas.to_json canvas) ] }) (Canvas.of_value canvas))
    | V_constr { constructor; arguments } -> Result.map (fun arguments -> Value.V_constr { constructor; arguments }) (all carried arguments)
    | V_list items -> Result.map (fun items -> Value.V_list items) (all carried items)
    | V_tuple items -> Result.map (fun items -> Value.V_tuple items) (all carried items)
    | V_record fields ->
        Result.map (fun fields -> Value.V_record fields) (all (fun (label, field) -> Result.map (fun field -> (label, field)) (carried field)) fields)
    | V_labelled { sources; value } -> Result.map (fun value -> Value.V_labelled { sources; value }) (carried value)
    | V_number _ | V_string _ | V_char _ | V_bool _ | V_unit | V_closure _ | V_task _ | V_json _ -> Ok value
  in
  Result.map Wire.json (carried value)

let drew t name manifest live previous =
  let widget_attribute = ("teaide.widget", `String name) in
  Telemetry.Span.run ~measure:{ histogram = Widget_view; attributes = [ widget_attribute ] } Nested "widget.view" [ widget_attribute ]
  @@ fun span ->
  Telemetry.Span.outcome span failure_code
  @@ Result.bind (Result.map_error failure (Live.drawn live))
  @@ fun value ->
  Result.map
       (fun tree ->
         let read_fields json = Result.to_option (Derived.read Widget_fields.of_json json) in
         let rec parts found (json : Yojson.Safe.t) =
           match json with
           | `List [ `String "Markdown"; `String source ] ->
               let fenced = List.exists (fun line -> String.starts_with ~prefix:"```widget " (String.trim line)) (String.split_on_char '\n' source) in
               if fenced && not (List.mem Protocol.Embeds found) then found @ [ Protocol.Embeds ] else found
           | `List [ `String "LiveTile"; node ] -> (
               match read_fields node with
               | Some { body; _ } -> Option.fold ~none:found ~some:(fun body -> parts found (Derived.Foreign.given body)) body
               | None -> parts found node)
           | `List (`String tag :: rest) ->
               List.fold_left parts
                 (Option.fold ~none:found
                    ~some:(fun part -> if List.mem part found then found else found @ [ part ])
                    (List.assoc_opt tag [ ("Terminal", Protocol.Holds_terminal); ("FindInFiles", Finds_in_files); ("Embed", Embeds) ]))
                 rest
           | `List items -> List.fold_left parts found items
           | json ->
               Option.fold ~none:found ~some:(List.fold_left (fun found (_, child) -> parts found child) found) (Derived.Object.fields json)
         in
         let looks =
           {
             shape =
               (let rec shape (json : Yojson.Safe.t) =
                  match json with
                  | `List [ `String "LiveTile"; node ] -> (
                      match read_fields node with
                      | Some { body = Some body; _ } -> shape (Derived.Foreign.given body)
                      | Some _ | None -> Protocol.Card_shape)
                  | `List [ `String "Screen"; node ] -> (
                      match read_fields node with
                      | Some { title = Some title; _ } -> Protocol.Screen_shape { title }
                      | Some _ | None -> Card_shape)
                  | _ -> Card_shape
                in
                shape tree);
             parts = parts [] tree;
           }
         in
         if Some looks <> previous then append t (Widget_live { widget = Widget_id name; shape = looks.shape; parts = looks.parts });
         let version = Display.publish t.display (Widget_id name) tree in
         (let asked =
            match Manifest.chat manifest with
            | In_chats { section; bar } -> Option.bind (Chat_api.Appearance.asked tree) (Chat_api.Appearance.granted section.appears bar)
            | Not_in_chats -> None
          in
          match (asked, Hashtbl.find_opt t.appearing name) with
          | Some place, Some shown when shown.place = place -> ()
          | Some place, (Some _ | None) ->
              Hashtbl.replace t.appearing name { place; since = Unix.gettimeofday (); showing = Up };
              append t (Chat_appeared { widget = Widget_id name; place })
          | None, Some { showing = Up; _ } ->
              Hashtbl.remove t.appearing name;
              append t (Chat_vanished { widget = Widget_id name })
          | None, Some { showing = Spent; _ } -> Hashtbl.remove t.appearing name
          | None, None -> ());
         { value; looks; version })
       (displayed value)

let broken t name failure =
  Telemetry.Log.write Error "widget.failed" [ ("teaide.widget", `String name); ("teaide.failure", `String (failure_code failure)) ];
  append t (Widget_failed { widget = Widget_id name; failure });
  Broken failure

(** Whether a widget is drawn only while someone sees it. *)
type drawing = Visible | Always

let superseded t name program =
  let mine, others = List.partition (fun (made_by, _) -> made_by == program) (Option.value ~default:[] (Hashtbl.find_opt t.late name)) in
  Hashtbl.replace t.late name mine;
  List.iter (fun (_, waiting) -> Lwt.cancel waiting) others

let rec settled bus program live tasks =
  let open Lwt_result.Syntax in
  let patience = Duration.of_seconds 1. in
  let rec go fuel live tasks =
    match tasks with
    | [] -> Lwt.return_ok live
    | _ when fuel = 0 -> Lwt.return_error Protocol.Endless_commands
    | task :: rest -> (
        let answer = ran bus program task in
        let* came = Lwt_result.ok (Duration.timeout patience ~late:None (Lwt.map Option.some (Lwt.protected answer))) in
        match came with
        | Some message ->
            let* message = Lwt.return message in
            let* live, more = Lwt.return (Result.map_error failure (Live.updated live message)) in
            go (fuel - 1) live (rest @ more)
        | None ->
            let (Protocol.Widget_id name) = bus.widget in
            let waiting = Lwt.bind answer (arrived ~drawing:Visible bus program (fuel - 1) rest) in
            Hashtbl.replace bus.host.late name ((program, waiting) :: Option.value ~default:[] (Hashtbl.find_opt bus.host.late name));
            Lwt.async (fun () ->
                Lwt.catch (fun () -> waiting) (fun _ -> Lwt.return_unit)
                |> Lwt.map (fun () ->
                       Hashtbl.replace bus.host.late name
                         (List.filter (fun (_, known) -> known != waiting) (Option.value ~default:[] (Hashtbl.find_opt bus.host.late name)))));
            Lwt.return_ok live)
  in
  go 64 live tasks

and listened t name manifest program live fed =
  let open Lwt_result.Syntax in
  let bus = bus t name manifest in
  let digest source json =
    match Hashtbl.find_opt t.digests source with
    | Some (seen, digest) when seen == json -> digest
    | Some _ | None ->
        let digest = Digest.to_hex (Digest.string (Yojson.Safe.to_string json)) in
        Hashtbl.replace t.digests source (json, digest);
        digest
  in
  let rec go fuel course live fed =
    let* listens = Lwt.return (Result.map_error failure (Live.listening live)) in
    let fed = List.filter (fun (source, _) -> List.exists (fun (l : Live.listening) -> l.source = source) listens) fed in
    let unfed (listening : Live.listening) =
      match data bus listening.source with
      | None | Some `Null -> None
      | Some json ->
          let digest = digest listening.source json in
          if List.assoc_opt listening.source fed = Some digest then None else Some (listening, digest)
    in
    match List.find_map unfed listens with
    | None -> Lwt.return_ok (live, fed, course)
    | Some _ when fuel = 0 -> Lwt.return_error Protocol.Restless_subscriptions
    | Some (listening, digest) ->
        let* live =
          Telemetry.Span.lwt
            ~measure:{ histogram = Widget_update; attributes = [ ("teaide.widget", `String name); ("teaide.cause", `String "listen") ] }
            (if String.starts_with ~prefix:"mcp:telemetry/" listening.source then Nested else Entry)
            "widget.listen"
            [ ("teaide.widget", `String name); ("teaide.source", `String listening.source) ]
            (fun span ->
              Lwt.map (Telemetry.Span.outcome span failure_code)
                (settled bus program live [ listening.task ]))
        in
        go (fuel - 1) Moved live ((listening.source, digest) :: List.remove_assoc listening.source fed)
  in
  go 32 Still live fed

and moved ~drawing t name (running : running) =
  let refreshed (running : running) =
    let shown = match drawing with Always -> Protocol.Shown | Visible -> Display.shown t.display (Widget_id name) in
    match (running.view, shown, Manifest.chat running.manifest) with
    | Behind drawn, Shown, _ | Behind drawn, Hidden, In_chats ({ section = { appears = _ :: _; _ }; _ } | { bar = Bar _; _ }) ->
        Result.fold ~ok:(fun drawn -> Running { running with view = Current drawn; renders = Renders.drawn ~version:drawn.version drawn.value running.renders }) ~error:(broken t name) (drew t name running.manifest running.live (Some drawn.looks))
    | Behind _, Hidden, (Not_in_chats | In_chats { section = { appears = []; _ }; bar = No_bar }) ->
        Display.behind t.display (Widget_id name);
        Running running
    | Current _, (Shown | Hidden), _ -> Running running
  in
  Lwt.map
    (Result.fold ~error:(broken t name) ~ok:(fun (live, fed, course) ->
         refreshed
           {
             running with
             live;
             fed;
             view = (match (course, running.view) with Moved, Current drawn -> Behind drawn | Still, view | Moved, (Behind _ as view) -> view);
           }))
    (listened t name running.manifest running.program running.live running.fed)

and still t name program =
  match Hashtbl.find_opt t.entries name with
  | Some ({ built = Running running; _ } as entry) when running.program == program -> Some (entry, running)
  | Some _ | None -> None

and advanced ~drawing t name (entry, running) updated =
  let (Current drawn | Behind drawn) = running.view in
  match updated with
  | Error failure ->
      Hashtbl.replace t.entries name { entry with built = broken t name failure };
      Lwt.return []
  | Ok (live, tasks) ->
      Lwt.map
        (fun built ->
          Hashtbl.replace t.entries name { entry with built };
          tasks)
        (moved ~drawing t name { running with live; view = Behind drawn })

and performed ~drawing bus program fuel tasks =
  let (Protocol.Widget_id name) = bus.widget in
  match tasks with
  | [] -> Lwt.return_unit
  | _ :: _ when fuel <= 0 ->
      Lwt_mutex.with_lock bus.host.lock (fun () ->
          Option.fold ~none:Lwt.return_unit
            ~some:(fun found -> Lwt.map ignore (advanced ~drawing bus.host name found (Error Protocol.Endless_commands)))
            (still bus.host name program))
  | task :: rest -> Lwt.bind (ran bus program task) (arrived ~drawing bus program (fuel - 1) rest)

and arrived ~drawing bus program fuel rest message =
  let (Protocol.Widget_id name) = bus.widget in
  Lwt.bind
    (Lwt_mutex.with_lock bus.host.lock (fun () ->
         Option.fold ~none:(Lwt.return [])
           ~some:(fun ((_, running) as found) ->
             advanced ~drawing bus.host name found (Result.bind message (fun message -> Result.map_error failure (Live.updated running.live message))))
           (still bus.host name program)))
    (fun more -> performed ~drawing bus program fuel (rest @ more))

let libraries sources =
  let imports text =
    List.filter_map
      (fun line -> match String.split_on_char ' ' (String.trim line) with "import" :: module_name :: _ -> Some module_name | _ -> None)
      (String.split_on_char '\n' text)
  in
  let rec closure found = function
    | [] -> found
    | text :: rest ->
        let fresh = List.filter (fun (name, _) -> List.mem name (imports text) && not (List.mem_assoc name found)) shipped.imported in
        closure (found @ fresh) (rest @ List.map snd fresh)
  in
  let picked = closure [] sources in
  shipped.always @ List.filter (fun (name, _) -> List.mem_assoc name picked) shipped.imported

let build (t : t) name modules ceiling ~path ~config =
  Telemetry.Span.lwt Entry "widget.build" [ ("teaide.widget", `String name) ] @@ fun span ->
  Lwt.map (fun built ->
      ignore (Telemetry.Span.outcome span Fun.id (Result.map_error (fun _ -> "widget.failed") (Result.map ignore built)));
      built)
  @@
  let main = { Value.module_name = name; name = "main" } in
  match (List.exists (fun (module_name, _) -> List.mem module_name (taken t)) modules, Optimised.of_modules modules) with
  | true, _ -> Lwt.return_error Protocol.Name_taken
  | false, Error uses -> Lwt.return_error (Protocol.Compile_failed { report = Optimised.report modules uses })
  | false, Ok optimised -> (
    let modules = Optimised.modules optimised in
    let sources = libraries (List.map snd modules) @ modules in
    match
      ( ceiling (List.map snd sources),
        try compiled ~folder:t.workspace.compiled (devices t) sources ~entries:[ main ]
        with Diagnostic.Failure.Found found -> Error (Diagnostic.Failure.show found) )
    with
    | Error failure, _ -> Lwt.return_error failure
    | Ok _, Error report -> Lwt.return_error (Protocol.Compile_failed { report })
    | Ok manifest, Ok modules -> (
        Hashtbl.replace t.reach name
          (match (Manifest.people manifest, Manifest.account manifest) with
          | (No_people | See_people), No_account -> Display.Sent
          | Invite_people, _ | _, (See_account | Sign_in_account) -> Display.Withheld);
        let program = Interp.load ~budget:(Each 5_000_000) ~space:(space t).widget modules in
        match Live.started program main with
        | Error error -> Lwt.return_error (failure error)
        | Ok (live, tasks) ->
            let open Lwt_result.Syntax in
              (let* live = settled (bus t name manifest) program live tasks in
               let sources =
                 Result.fold ~error:(fun _ -> [])
                   ~ok:
                     (List.map (fun (l : Live.listening) ->
                          match String.index_opt l.source '/' with
                          | Some slash when String.starts_with ~prefix:"mcp:" l.source -> String.sub l.source 4 (slash - 4)
                          | _ -> l.source))
                   (Live.listening live)
                 |> List.sort_uniq compare
               in
               append t (Widget_installed { widget = Widget_id name; title = Option.value ~default:(Layer.worded name) (Hashtbl.find_opt t.titles name); source = String.concat ", " sources; path; config });
               let* live, fed, _ = listened t name manifest program live [] in
               let* drawn = Lwt.return (drew t name manifest live None) in
               Lwt.return_ok { program; manifest; live; fed; view = Current drawn; renders = Renders.drawn ~version:drawn.version drawn.value Renders.empty })))

let candidate (t : t) name modules =
  let open Lwt_result.Syntax in
  let main = { Value.module_name = name; name = "main" } in
  let broken result = Result.map_error (fun failure -> Protocol.Layer_broken { failure }) result in
  let sources = libraries (List.map snd modules) @ modules in
  let manifest = Manifest.declared (devices t) (List.map snd sources) in
  let* program =
    Lwt.return
      (Result.map
         (Interp.load ~budget:(Each 5_000_000) ~space:(space t).layer)
         (Result.map_error
            (fun report -> Protocol.Layer_broken { failure = Compile_failed { report } })
            (compiled ~folder:t.workspace.compiled (devices t) sources ~entries:[ main ])))
  in
  let* live, tasks = Lwt.return (broken (Result.map_error failure (Live.started program main))) in
  let* live = Lwt.map broken (settled (bus t name manifest) program live tasks) in
  let* live, fed, _ = Lwt.map broken (listened t name manifest program live []) in
  let* value = Lwt.return (broken (Result.map_error failure (Live.drawn live))) in
  let* desktop =
    Lwt.return
      (Result.map_error
         (fun (`Desktop (Layers.Desktop.Misshaped { part; found })) -> Protocol.Layer_not_a_desktop { report = part ^ ": " ^ found })
         (Layers.Desktop.of_wire (Wire.json value)))
  in
  Option.fold
    ~none:(Lwt.return_ok ({ compiled = program; manifest; started = live; fed_with = fed }, desktop))
    ~some:(fun chord -> Lwt.return_error (Protocol.Layer_binds_system_key { chord = Layers.Desktop.chord_text chord }))
    (Layers.Desktop.system_binding desktop)

let restack_pack (t : t) ((pack, viewer), stacked) =
  let open Lwt.Syntax in
  let report : Protocol.layer_failure -> string = function
    | Layer_broken { failure = Compile_failed { report } | Crashed { report } | Interpreter_stuck { report } | Too_large { report } | Misshaped { report } } -> report
    | Layer_broken { failure } -> failure_code failure
    | Layer_binds_system_key { chord } -> "It binds " ^ chord ^ ", a key of the system's: the palette, Escape and Space stay the system's."
    | Layer_not_a_desktop { report } -> "It does not draw a desktop: " ^ report
  in
  let module_name = starter_module pack in
  let starter packs = List.fold_left Filename.concat packs [ pack; module_name ^ ".elm" ] in
  let places starter = { Layers.Stack.config = t.workspace.config; project = t.project; pack; starter; viewer } in
  let built_in =
    Option.bind (Result.to_option (Elm_source.Header.read Built_in.home)) (fun (header : Elm_source.Header.t) ->
        if Elm_source.Module_name.to_string header.name = module_name then
          Option.map
            (fun packs -> Layers.Stack.built_in (places (starter packs)) ~source:Built_in.home)
            (List.find_map (function packs, Shipped_packs -> Some packs | _, Project_packs -> None) t.packs)
        else None)
  in
  let discovered =
    Option.fold ~none:built_in
      ~some:(fun found -> Result.fold ~ok:Option.some ~error:(fun (`Stack _) -> built_in) (Layers.Stack.discover (places found)))
      (List.find_opt Sys.file_exists (List.map (fun (packs, _) -> starter packs) t.packs))
  in
  match discovered with
  | None -> Lwt.return_unit
  | Some stack -> (
      let known = !stacked in
      let generation = Integration.Hub.generation t.hub in
      match known.found with
      | Some found when Digest.equal (Layers.Stack.digest found) (Layers.Stack.digest stack) && (known.standing = Whole || known.generation = generation) ->
          let context = Layers.Stack.context stack t.workspace.mode known.states in
          if context <> known.context then begin
            stacked := { known with found = Some stack; context };
            Lwt_condition.broadcast t.woken ()
          end;
          Lwt.return_unit
      | Some _ | None ->
          let name = Layers.Stack.surface stack in
          let mode = t.workspace.mode in
          let layers = match mode with Full_stack -> Layers.Stack.size stack | Safe_stack -> 0 in
          let good =
            match mode with
            | Safe_stack -> None
            | Full_stack ->
                Option.bind known.last_good (fun good ->
                    if Digest.equal (Layers.Stack.digest good) (Layers.Stack.digest stack) || Layers.Stack.surface good <> name then None else Some good)
          in
          let* outcome =
            Layers.Stack.resolve ~layers
              ~attempt:(fun k -> candidate t name (Layers.Stack.modules stack k))
              ~last_good:(Option.map (fun good () -> candidate t name (Layers.Stack.modules good (Layers.Stack.size good))) good)
              ~blamed:(function Layer_broken { failure = Compile_failed { report } } -> Layers.Stack.named stack report | _ -> None)
          in
          let* outcome, kept =
            match (outcome, built_in) with
            | Unbuilt failure, Some fallback when not (Digest.equal (Layers.Stack.digest fallback) (Layers.Stack.digest stack)) ->
                Lwt.map
                  (Result.fold
                     ~ok:(fun running -> (Layers.Stack.Kept_last_good { running; culprit = Starter_broke; failure }, Some fallback))
                     ~error:(fun _ -> (Layers.Stack.Unbuilt failure, None)))
                  (candidate t name (Layers.Stack.modules fallback 0))
            | outcome, _ -> Lwt.return (outcome, good)
          in
          let states = Layers.Stack.states stack mode outcome ~report in
          stacked :=
            {
              found = Some stack;
              states;
              context = Layers.Stack.context stack mode states;
              generation;
              standing = (match outcome with Built _ -> Whole | Kept_last_good _ | Fell_back _ | Unbuilt _ -> Partial);
              last_good = (match (outcome, mode) with Built _, Full_stack -> Some stack | _ -> known.last_good);
            };
          let failed (layer : Layers.Stack.layer) failure = append t (Workspace_failed { scope = layer.scope; path = layer.path; failure }) in
          let blamed index = Option.value ~default:stack.starter (List.nth_opt stack.layers index) in
          (match outcome with
          | Built _ -> (
              append t (Workspace_built { stack = Layers.Stack.entries stack layers; mode });
              match (mode, viewer) with
              | Safe_stack, _ | Full_stack, Layers.Stack.Member _ -> ()
              | Full_stack, Layers.Stack.Owner -> (
                  let folder = List.fold_left Filename.concat t.project [ ".teaide"; "os"; "last-good" ] in
                  let rec made dir =
                    if not (Sys.file_exists dir) then begin
                      made (Filename.dirname dir);
                      Sys.mkdir dir 0o755
                    end
                  in
                  try
                    made folder;
                    Out_channel.with_open_bin (Filename.concat folder (last_good_file t.workspace pack)) (fun channel ->
                        Out_channel.output_string channel (Yojson.Safe.to_string (Layers.Stack.to_json stack)))
                  with Sys_error report -> Telemetry.Log.write Error "workspace.last_good_unsaved" [ ("teaide.report", `String report) ]))
          | Kept_last_good { culprit; failure; _ } ->
              failed (match culprit with Starter_broke -> stack.starter | Layer_broke index -> blamed index) failure;
              Option.iter (fun kept -> append t (Workspace_fell_back { fallback = To_last_good; stack = Layers.Stack.entries kept (Layers.Stack.size kept) })) kept
          | Fell_back { prefix; failure; _ } ->
              failed (blamed prefix) failure;
              append t (Workspace_fell_back { fallback = To_prefix; stack = Layers.Stack.entries stack prefix })
          | Unbuilt failure -> failed stack.starter failure);
          let installed ((chosen : candidate), _) =
            if Hashtbl.find_opt t.packed name <> Some pack then begin
              Hashtbl.replace t.packed name pack;
              append t (Pack_installed { widget = Widget_id name; pack })
            end;
            let previous =
              Option.bind (Hashtbl.find_opt t.entries name) (fun entry ->
                  match entry.built with Running { view = Current drawn | Behind drawn; _ } -> Some drawn.looks | Waiting _ | Broken _ -> None)
            in
            Lwt.map
              (Result.iter (fun (live, fed, _) ->
                   Result.iter
                     (fun drawn ->
                       superseded t name chosen.compiled;
                       Hashtbl.replace t.entries name
                         { stamp = ""; generation; key = Layers.Stack.digest stack; source = None; built = Running { program = chosen.compiled; manifest = chosen.manifest; live; fed; view = Current drawn; renders = Renders.drawn ~version:drawn.version drawn.value Renders.empty }; doc = None; accepts = [] })
                     (drew t name chosen.manifest live previous)))
              (listened t name chosen.manifest chosen.compiled chosen.started chosen.fed_with)
          in
          match outcome with
          | Built running | Kept_last_good { running; _ } | Fell_back { running; _ } -> installed running
          | Unbuilt _ -> Lwt.return_unit)

let run (t : t) =
  let rights_seen = ref 0 in
  let listed folder = match Sys.readdir folder with exception Sys_error _ -> [] | names -> Array.to_list names in
  let elm folder =
    List.filter_map
      (fun file ->
        let name = Filename.remove_extension file in
        if Filename.extension file = ".elm" && String.length name > 0 && Char.uppercase_ascii name.[0] = name.[0] then Some (name, Filename.concat folder file) else None)
      (listed folder)
  in
  let app folder origin =
    Option.map
      (fun text ->
        Result.fold
          ~ok:(fun (app : Apps.App.t) -> List.map (fun entry -> (entry, Entry { folder; app }, origin)) (fst app.entries :: snd app.entries))
          ~error:(fun (`App error) -> [ (starter_module (Filename.basename folder), Unreadable { folder; report = Apps.App.explained error }, origin) ])
          (Apps.App.parse text))
      (match In_channel.with_open_bin (Filename.concat folder "app.json") In_channel.input_all with text -> Some text | exception Sys_error _ -> None)
  in
  let files folder origin =
    Option.value (app folder origin)
      ~default:
        (List.concat_map (fun inner -> Option.value ~default:[] (app (Filename.concat folder inner) origin)) (List.sort String.compare (listed folder))
        @ List.map (fun (name, path) -> (name, Alone path, origin)) (elm folder))
  in
  let redrawn due =
    Hashtbl.fold (fun name entry acc -> (name, entry) :: acc) t.entries []
    |> Lwt_list.iter_s (fun (name, entry) ->
           match entry.built with
           | Running running when due name running = `Due ->
               Lwt.map (fun built -> Hashtbl.replace t.entries name { entry with built }) (moved ~drawing:Visible t name running)
           | Running _ | Waiting _ | Broken _ -> Lwt.return_unit)
  in
  let awaited () =
    redrawn (fun name running ->
        match (running.view, Display.shown t.display (Widget_id name)) with Behind _, Shown -> `Due | (Behind _ | Current _), _ -> `Later)
  in
  let scan reach =
    let through = Log.last t.log in
    Lwt.map (fun () -> rights_seen := through) @@
    let events = lazy (Log.since t.log 0) in
    let standings = Hashtbl.create 4 in
    let standing name (app : Apps.App.t) =
      match Hashtbl.find_opt standings (Apps.App.Name.to_string app.name) with
      | Some standing -> standing
      | None ->
          let rights = Apps.App.lines app in
          let installed =
            Option.bind (Store.Installed.find ~config:t.workspace.config app.name) (fun (installed : Store.Installed.t) ->
                match installed.app = app with true -> Some installed | false -> None)
          in
          let asked =
            List.find_map
              (fun (event : Protocol.event) ->
                match event.body with
                | Consent_asked { consent; call = App_rights { app = named; author; rights = asked; _ }; _ }
                  when named = Apps.App.Name.to_string app.name && author = app.author && asked = rights ->
                    Some consent
                | _ -> None)
              (Lazy.force events)
          in
          let answer =
            Option.fold ~none:Rights.Unasked
              ~some:(fun consent ->
                Option.value ~default:Rights.Unanswered
                  (List.find_map
                     (fun (event : Protocol.event) ->
                       match event.body with
                       | Consent_answered { consent = answered; grant = Once | Always; _ } when answered = consent -> Some Rights.Allowed
                       | Consent_answered { consent = answered; grant = Deny; _ } when answered = consent -> Some Rights.Denied
                       | _ -> None)
                     (Lazy.force events)))
              asked
          in
          let standing =
            Rights.standing (Hashtbl.find_opt t.provenances name)
              ~installed:(Option.bind installed (fun (installed : Store.Installed.t) -> match installed.grant with Consented agreed -> Some agreed | Unasked -> None))
              ~rights answer
          in
          (match (standing, answer) with
          | Withheld, Unasked ->
              Consent.offer t.log ~session:t.session (For_widget (Widget_id name))
                (App_rights
                   {
                     app = Apps.App.Name.to_string app.name;
                     title = app.title;
                     version = Apps.App.Version.to_string app.version;
                     author = app.author;
                     standing = (match installed with Some { verdict = Verified _; _ } -> Known_author | Some _ | None -> Unknown_author);
                     reach = (match app.bar with No_bar -> None | Bar { reach = In_bar_only; _ } -> Some Protocol.In_bar_only | Bar { reach = Above_apps; _ } -> Some Protocol.Above_apps);
                     rights;
                     access = Some (Apps.App.access app);
                   })
          | Withheld, (Unanswered | Allowed | Denied) | Granted, _ -> ());
          Hashtbl.replace standings (Apps.App.Name.to_string app.name) standing;
          standing
    in
    let chats = Hashtbl.create 4 in
    let in_chats (app : Apps.App.t) : Manifest.chat =
      let named = Apps.App.Name.to_string app.name in
      let bar = app.bar in
      match (app.chat, bar, Hashtbl.find_opt chats named) with
      | _, _, Some found -> found
      | { listening = Deaf; appears = []; opens = []; previews = []; _ }, No_bar, None -> Not_in_chats
      | section, _, None ->
          let rights = Apps.App.lines app in
          let events = Lazy.force events in
          let asked =
            List.filter_map
              (fun (event : Protocol.event) ->
                match event.body with
                | Consent_asked { consent; call = App_rights { app = asking; author; rights = asked; _ }; _ } when asking = named && author = app.author && asked = rights ->
                    Some consent
                | _ -> None)
              events
          in
          let found =
            List.fold_left
              (fun (found : Manifest.chat) (event : Protocol.event) ->
                match event.body with
                | Consent_answered { consent; grant = Once | Always; _ } when List.mem consent asked -> In_chats { section; bar }
                | Consent_answered { consent; grant = Deny; _ } when List.mem consent asked -> Not_in_chats
                | Chat_access_removed { app = removed } when removed = named -> Not_in_chats
                | _ -> found)
              (match Store.Installed.find ~config:t.workspace.config app.name with
              | Some { grant = Consented agreed; app = kept; _ } when kept = app && agreed = rights -> In_chats { section; bar }
              | Some _ | None -> Not_in_chats)
              events
          in
          let told =
            List.fold_left
              (fun told (event : Protocol.event) ->
                match event.body with
                | Chat_access_granted { app = granted; rights = told; _ } when granted = named -> Some told
                | Chat_access_removed { app = removed } when removed = named -> None
                | _ -> told)
              None events
          in
          (match (found, told) with
          | In_chats _, Some told when told = rights -> ()
          | In_chats _, (Some _ | None) ->
              append t
                (Chat_access_granted
                   { app = named; widget = Widget_id (fst app.entries); title = app.title; rights; opens = List.map (fun (opener : Apps.App.Chat.opener) -> opener.subject) section.opens })
          | Not_in_chats, _ -> ());
          Hashtbl.replace chats named found;
          found
    in
    let chatted : Manifest.chat -> string = function Not_in_chats -> "not-in-chats" | In_chats _ -> "in-chats" in
    let packed = List.concat_map (fun (packs, folder) -> List.concat_map (fun pack -> files (Filename.concat packs pack) (Pack { pack; folder })) (listed packs)) t.packs in
    let found =
      List.fold_left
        (fun found (name, making, origin) -> if List.exists (fun (known, _, _) -> known = name) found then found else (name, making, origin) :: found)
        []
        (List.concat_map (fun (folder, origin) -> files folder origin) (t.folders @ List.map (fun folder -> (folder, Installed)) (Store.Installed.folders ~config:t.workspace.config))
        @ List.filter
           (fun (name, _, origin) ->
             match origin with
             | Pack { pack; _ } when List.mem pack t.workspace.starters && name = starter_module pack -> wanted t (pack, Layers.Stack.Owner)
             | Pack _ | Personal | Installed | Project -> true)
           packed)
      |> List.rev
      |> List.stable_sort (fun (_, making, origin) (_, other_making, other_origin) ->
             let rank making origin =
               match (origin, making) with Pack _, Entry _ -> 0 | Pack _, (Alone _ | Unreadable _) -> 1 | (Project | Personal | Installed), _ -> 2
             in
             Int.compare (rank making origin) (rank other_making other_origin))
      |> List.filter (fun (_, making, origin) ->
             match (reach, origin, making) with
             | `Everything, _, _ | `Apps, Pack _, Entry _ -> true
             | `Apps, Pack _, (Alone _ | Unreadable _) | `Apps, (Project | Personal | Installed), _ -> false)
    in
    (match reach with `Everything -> t.scanned <- Scanned (List.map (fun (name, _, _) -> name) found) | `Apps -> ());
    let program making =
      let text path = match In_channel.with_open_bin path In_channel.input_all with text -> Some text | exception Sys_error _ -> None in
      Option.map
        Rights.program
        (match making with
        | Alone path -> Option.map (fun source -> [ source ]) (text path)
        | Entry { folder; _ } ->
            List.fold_right
              (fun (label, path) kept -> Option.bind kept (fun kept -> Option.map (fun source -> label :: source :: kept) (text path)))
              (("app.json", Filename.concat folder "app.json") :: List.sort compare (elm folder))
              (Some [])
        | Unreadable _ -> None)
    in
    List.iter
      (fun (name, making, origin) ->
        Hashtbl.replace t.provenances name
          (match (origin, making) with
          | Pack { folder = Shipped_packs; _ }, _ -> Consent.Shipped
          | Pack { folder = Project_packs; pack }, _ ->
              Rights.copy (program making)
                ~shipped:
                  (List.filter_map
                     (fun (_, shipped, _) -> program shipped)
                     (List.filter (fun (twin, _, from) -> twin = name && from = Pack { pack; folder = Shipped_packs }) packed))
          | Personal, (Alone _ | Entry _) -> Made
          | Installed, Entry { app = { server = Some server; _ } as app; _ } -> (
              match Store.Installed.find ~config:t.workspace.config app.name with
              | Some { grant = Consented _; app = installed; _ } when installed = app -> Serving (Apps.App.Name.to_string server.name)
              | Some _ | None -> Foreign)
          | Personal, Unreadable _ | Installed, _ | Project, _ -> Foreign))
      found;
    let _, builtin_modules = builtins t in
    let integrations =
      lazy
        ( List.filter_map
            (fun device ->
              Option.map
                (fun module_name -> (module_name, Device.source device))
                (match device with Device.Hosted hosted -> Some hosted.name | Device.Api api -> Some (Api.name api) | _ -> None))
            (devices t),
          List.map
            (fun (summary : Integration.Hub.Summary.t) -> (summary.module_, summary.mode ^ Yojson.Basic.to_string (Integration.Hub.Summary.link_to_json summary.link)))
            (Integration.Hub.summaries t.hub) )
    in
    let imports text =
      List.filter_map
        (fun line -> match String.split_on_char ' ' (String.trim line) with "import" :: module_name :: _ -> Some module_name | _ -> None)
        (String.split_on_char '\n' text)
    in
    let read path = match In_channel.with_open_bin path In_channel.input_all with text -> Some text | exception Sys_error _ -> None in
    Lwt_list.iter_s
      (fun (name, making, origin) ->
        (match origin with
        | Pack { pack; _ } when Hashtbl.find_opt t.packed name <> Some pack ->
            Hashtbl.replace t.packed name pack;
            append t (Pack_installed { widget = Widget_id name; pack })
        | Pack _ | Personal | Installed | Project -> ());
        let generation = Integration.Hub.generation t.hub in
        let times paths =
          List.filter_map (fun path -> match (Unix.stat path).st_mtime with time -> Some (Printf.sprintf "%s %h" path time) | exception Unix.Unix_error _ -> None) paths
        in
        let held = function Manifest.Granted -> "granted" | Withheld -> "withheld" in
        let stamp =
          String.concat " "
            (match making with
            | Alone path -> times [ path ]
            | Unreadable { folder; _ } -> times [ Filename.concat folder "app.json" ]
            | Entry { folder; app } -> held (standing name app) :: chatted (in_chats app) :: times (Filename.concat folder "app.json" :: List.map snd (elm folder)))
        in
        let modules =
          match making with
          | Alone path -> Option.fold ~none:[] ~some:(fun source -> [ (name, source) ]) (read path)
          | Entry { folder; _ } -> List.filter_map (fun (module_name, path) -> Option.map (fun source -> (module_name, source)) (read path)) (elm folder)
          | Unreadable _ -> []
        in
        match (Hashtbl.find_opt t.entries name, making, modules) with
        | Some entry, _, _ when entry.stamp = stamp && entry.generation = generation -> Lwt.return_unit
        | _, Unreadable { report; _ }, _ ->
            Hashtbl.replace t.entries name { stamp; generation; key = Digest.string report; source = None; built = broken t name (App_unreadable { report }); doc = None; accepts = [] };
            Lwt.return_unit
        | _, (Alone _ | Entry _), [] -> Lwt.return_unit
        | known, (Alone _ | Entry _), _ :: _ -> (
            let sources, links = Lazy.force integrations in
            let imported =
              List.sort_uniq compare
                (List.concat_map
                   (fun module_name ->
                     module_name
                     :: Option.fold ~none:[] ~some:imports
                          (List.assoc_opt module_name shipped.imported))
                   (List.concat_map (fun (_, source) -> imports source) modules))
            in
            let key =
              Digest.string
                (String.concat "\000"
                   ((match making with
                     | Entry { folder; app } -> [ folder; Apps.App.print app; held (standing name app); chatted (in_chats app) ]
                     | Alone path -> [ path ]
                     | Unreadable _ -> [])
                   @ List.concat_map (fun (module_name, source) -> [ module_name; source ]) modules
                   @ (String.concat "," (List.filter (String.equal name) (taken t))
                     :: List.concat_map
                          (fun module_name ->
                            [ module_name; Option.value ~default:"" (List.assoc_opt module_name sources); Option.value ~default:"" (List.assoc_opt module_name links) ])
                          imported)))
            in
            let doc = Option.bind (List.assoc_opt name modules) Self.Names.doc_of_source in
            let source =
              match (making, modules) with
              | Alone path, [ (_, source) ] -> Some (path, Digest.string source)
              | (Alone _ | Entry _ | Unreadable _), _ -> None
            in
            let accepts = Option.fold ~none:[] ~some:Self.Accepted.of_source (List.assoc_opt name modules) in
            match
              ( known,
                List.find_map
                  (fun module_name -> Option.map (fun absent -> (module_name, absent)) (Integration.Hub.absent t.hub ~module_name))
                  (List.filter (fun module_name -> not (List.mem module_name builtin_modules)) imported) )
            with
            | Some ({ built = Running _; _ } as entry), _ when Digest.equal entry.key key ->
                Hashtbl.replace t.entries name { entry with stamp; generation };
                Lwt.return_unit
            | Some ({ built = Running _; _ } as entry), Some (_, Connecting _) ->
                Hashtbl.replace t.entries name { entry with stamp; generation };
                Lwt.return_unit
            | Some ({ built = Waiting waited; _ } as entry), Some (_, Connecting title) when String.equal waited title ->
                Hashtbl.replace t.entries name { entry with stamp; generation; key; source; doc; accepts };
                Lwt.return_unit
            | _, Some (_, Connecting title) ->
                append t (Widget_waiting { widget = Widget_id name; integration = title });
                Hashtbl.replace t.entries name { stamp; generation; key; source; built = Waiting title; doc; accepts };
                Lwt.return_unit
            | Some ({ built = Broken _; _ } as entry), Some (_, (Switched_off _ | Held _ | Unlinked _)) when Digest.equal entry.key key ->
                Hashtbl.replace t.entries name { entry with stamp; generation };
                Lwt.return_unit
            | _, Some (module_name, Switched_off integration) ->
                Hashtbl.replace t.entries name { stamp; generation; key; source; built = broken t name (Integration_off { module_name; integration }); doc; accepts };
                Lwt.return_unit
            | _, Some (module_name, Held integration) ->
                Hashtbl.replace t.entries name { stamp; generation; key; source; built = broken t name (Integration_held { module_name; integration }); doc; accepts };
                Lwt.return_unit
            | _, Some (module_name, Unlinked { title; report }) ->
                Hashtbl.replace t.entries name { stamp; generation; key; source; built = broken t name (Integration_failed { module_name; integration = title; report }); doc; accepts };
                Lwt.return_unit
            | (Some _ | None), None ->
                (match making with Entry { app; _ } when name = fst app.entries -> Hashtbl.replace t.titles name app.title | Entry _ | Alone _ | Unreadable _ -> ());
                let ceiling sources =
                  match making with
                  | Entry { app; _ } ->
                      Result.map
                        (fun manifest -> match in_chats app with In_chats _ as chat -> Manifest.into_chats chat manifest | Not_in_chats -> manifest)
                        (Result.map_error
                           (fun (`Manifest ({ imported; right } : Manifest.missing)) -> Protocol.Right_missing { module_name = imported; right })
                           (Manifest.within app.rights (standing name app) (devices t) sources))
                  | Alone _ | Unreadable _ -> Ok (Manifest.declared (devices t) sources)
                in
                Lwt.bind (Lwt.pause ()) (fun () ->
                    Lwt.map
                      (fun built ->
                        (match (making, built, known) with
                        | Entry { app = { scheme = Some scheme; _ } as app; _ }, _, _ when name = fst app.entries -> (
                            let scheme = Apps.App.Scheme_name.to_string scheme in
                            let heard (state : Servers.Mounts.state) =
                              append t
                                (match state with
                                | Online -> Mount_online { mount = scheme; widget = Some (Widget_id name) }
                                | Offline why -> Mount_offline { mount = scheme; widget = Some (Widget_id name); why })
                            in
                            let mounted serving =
                              Option.iter (fun job -> Job.kill job (app.title ^ " was loaded again")) (Hashtbl.find_opt t.serving scheme);
                              Hashtbl.remove t.serving scheme;
                              Servers.Mounts.mounted (Servers.Core.mounts t.core) ~name:scheme ~handle:scheme
                                (Option.value ~default:Servers.Mounts.Reads
                                   (List.find_map (function Apps.App.Kind.Filesystem -> Some Servers.Mounts.Writes | View | Canvas | Server | Agent | Layer | Game -> None) (fst app.kinds :: snd app.kinds)))
                                ~heard serving
                            in
                            match (standing name app, built, known) with
                            | Withheld, _, _ -> mounted (Stopped (app.title ^ " waits for you to allow the rights it asks for"))
                            | Granted, Error _, Some { built = Running _; _ } -> ()
                            | Granted, Error failure, (Some { built = Waiting _ | Broken _; _ } | None) -> mounted (Stopped (app.title ^ " does not load: " ^ failure_code failure))
                            | Granted, Ok _, _ -> (
                                let global = { Value.module_name = name; name = "server" } in
                                match compiled ~folder:t.workspace.compiled (devices t) (libraries (List.map snd modules) @ modules) ~entries:[ global ] with
                                | Error report -> mounted (Stopped ("its server does not build: " ^ report))
                                | Ok compiled -> (
                                    let storage = Store.Storage.of_app ~config:t.workspace.config app.name in
                                    let job =
                                      Servers.Core.child t.core ~name:("app " ^ Apps.App.Name.to_string app.name ^ ", serving " ^ scheme ^ ":") ~journal:Job.Journal.unkept
                                        (let os = Os.only [] (Servers.granted ~project:t.project ~apis:[] ~untrusted:[]) in
                                         Result.value ~default:os (Store.Storage.bound storage os))
                                        Job.Quota.unlimited
                                    in
                                    let stopped why =
                                      Job.kill job why;
                                      mounted (Stopped why)
                                    in
                                    match Server.Program.started (Interp.load ~budget:(Each 5_000_000) ~space:(space t).widget compiled) global job with
                                    | Error error -> stopped ("its server does not start: " ^ failure_code (failure error))
                                    | Ok served when Server.Program.scheme served <> scheme ->
                                        stopped (Printf.sprintf "its server answers %s:, and app.json says %s:" (Server.Program.scheme served) scheme)
                                    | Ok served ->
                                        let answer = Server.Program.answered served in
                                        (match List.exists (function Apps.App.Kind.Filesystem -> true | View | Canvas | Server | Agent | Layer | Game -> false) (fst app.kinds :: snd app.kinds) with
                                        | false -> mounted (Answering (fun ~caller:_ request -> answer request))
                                        | true ->
                                            let quota = Store.Storage.Quota.of_settings ~config:t.workspace.config app.name in
                                            let kept path = Store.Storage.Path.of_string (scheme ^ "/" ^ path) in
                                            let restored =
                                              Lwt_list.iter_s
                                                (fun (place, text) ->
                                                  match String.split_on_char '/' (Store.Storage.Path.to_string place) with
                                                  | first :: (_ :: _ as rest) when first = scheme -> Lwt.map ignore (answer (Write { path = String.concat "/" rest; text }))
                                                  | _ -> Lwt.return_unit)
                                                (Store.Storage.files storage)
                                            in
                                            let rec kept_answer (request : Scheme.request) =
                                              match request with
                                              | Write { path; text } -> (
                                                  match Option.map (fun place -> Store.Storage.written storage quota place text) (kept path) with
                                                  | Some (Error (`Storage problem)) -> Lwt.return (Scheme.Refused (Store.Storage.explained problem))
                                                  | Some (Ok ()) | None -> answer request)
                                              | Remove path ->
                                                  Lwt.map
                                                    (fun (response : Scheme.response) ->
                                                      (match response with Done -> Option.iter (fun place -> ignore (Store.Storage.removed storage place)) (kept path) | _ -> ());
                                                      response)
                                                    (answer request)
                                              | List _ | Read _ | Search _ | Stat _ | Run _ -> answer request
                                              | Commit written ->
                                                  let put path = function Some text -> kept_answer (Write { path; text }) | None -> kept_answer (Remove path) in
                                                  let undone undo failed = Lwt.map (fun () -> failed) (Lwt_list.iter_s (fun (path, previous) -> Lwt.map ignore (put path previous)) undo) in
                                                  let rec applied undo = function
                                                    | [] -> Lwt.return Scheme.Done
                                                    | ({ path; text } : Scheme.written) :: rest ->
                                                        let replaced previous =
                                                          Lwt.bind (put path text) (function Done -> applied ((path, previous) :: undo) rest | failed -> undone ((path, previous) :: undo) failed)
                                                        in
                                                        Lwt.bind (answer (Read path)) (function
                                                          | Contents { text = was; _ } -> replaced (Some was)
                                                          | Missing _ -> replaced None
                                                          | failed -> undone undo failed)
                                                  in
                                                  applied [] written
                                            in
                                            mounted (Answering (fun ~caller:_ request -> Lwt.bind restored (fun () -> kept_answer request))));
                                        Hashtbl.replace t.serving scheme job)))
                        | (Entry _ | Alone _ | Unreadable _), _, _ -> ());
                        let built =
                          match (built, known, making) with
                          | Ok running, _, _ -> Running running
                          | Error failure, Some { built = Running running; _ }, Entry _ ->
                              append t (Widget_kept { widget = Widget_id name; failure });
                              Running running
                          | Error failure, _, _ -> broken t name failure
                        in
                        (match built with Running { program; _ } -> superseded t name program | Waiting _ | Broken _ -> ());
                        Hashtbl.replace t.entries name { stamp; generation; key; source; built; doc; accepts })
                      (Lwt.bind (awaited ()) (fun () ->
                           build t name modules ceiling
                             ~path:(match making with Alone path -> Some path | Entry { folder; _ } -> Some (Filename.concat folder (name ^ ".elm")) | Unreadable { folder; _ } -> Some folder)
                             ~config:(match origin with Personal | Installed -> Some (Config_folder.id t.own) | Project | Pack _ -> None))))))
      found
  in
  t.refresh_rights <-
    (fun () ->
      let through = Log.last t.log in
      let granted =
        List.filter_map
          (fun (event : Protocol.event) ->
            match event.body with
            | Consent_answered { consent; grant = Once | Always; _ } -> Some consent
            | _ -> None)
          (Log.since t.log !rights_seen)
      in
      if granted <> []
         && List.exists
              (fun (event : Protocol.event) ->
                match event.body with
                | Consent_asked { consent; call = App_rights _; _ } -> List.mem consent granted
                | _ -> false)
              (Log.since t.log 0)
      then scan `Everything
      else (
        rights_seen := through;
        Lwt.return_unit));
  let draw () = redrawn (fun _ _ -> `Due) in
  let briefed generation =
    if generation <> Integration.Hub.generation t.hub then begin
      let modules = List.map (fun outline -> "```elm\n" ^ outline ^ "\n```") (outlines t) in
      let debugger = Integration.Hub.module_name "debug" in
      let debugging =
        if List.exists (function Device.Hosted hosted -> hosted.name = debugger | _ -> false) (devices t) then
          [
            "## Debugging";
            String.concat debugger
              (String.split_on_char '@'
                 "The `debug` integration (module `@`) drives debuggers over the Debug Adapter Protocol: js-debug for Node and TypeScript, \
                  debugpy for Python, earlybird for OCaml bytecode, lldb-dap for C, C++, Rust and Swift. Paths are relative to the project \
                  root; lines start at 1. Set breakpoints with `@.debugSetBreakpoints {path, lines: [12, {line: 20, condition: \"total > \
                  3\"}]}`, then start with `@.debugLaunch {program: \"src/app.js\"}` (or `{command: \"npm run dev\", language: \"node\"}`, \
                  or `@.debugAttach {language, port}` / `{language, pid}`); it answers `{session, state}`. `@.debugStateFeed {}` follows the \
                  latest session: `{state: idle | starting | running | stopped | ended}`; when stopped it adds `stop` (a counter of pauses), \
                  `reason`, `thread`, `path`, `line`, `code` and `frames: [{id, name, path, line, column}]`. Read values with \
                  `@.debugScopes {frame}` -> `{scopes: [{name, reference}]}` and `@.debugVariables {reference}` -> `{variables: [{name, \
                  value, type, reference?}]}` (a variable with a reference expands), or `@.debugEvaluate {expression, frame?}` -> `{result, \
                  type}`. Move with `debugContinue`, `debugStepOver`, `debugStepIn`, `debugStepOut`, `debugPause`, `debugRestart` and \
                  `debugStop`; each answers the new state. `@.debugOutputFeed {}` is the debug console (`{lines: [{category, text}]}`) \
                  and `@.debugBreakpointsFeed {}` lists breakpoints with `state: bound | unbound | pending`. Every call takes an optional \
                  `session`, the latest live one by default. Failures carry codes: `adapter_missing` (with the install command), \
                  `adapter_installing` (try again shortly), `not_stopped`, `not_running`, `no_session`, `unknown_session`. A ready panel: \
                  `main = Auto.feed \"Debugger\" (@.debugStateFeed (Encode.object []))`.");
          ]
        else []
      in
      Out_channel.with_open_bin t.brief (fun channel ->
          output_string channel
            (String.concat "\n\n"
               ([
                  "# How to write a TeaIDE widget";
                  "A widget is a file widgets/Name.elm in Dartea (Elm). The module exposes main: `Widget.live source view` or `Live.program { init, update, view, subscriptions }`. Draw only with the constructors of the Widget module. Read the log through Bus and the integrations through their modules: `nameFeed arguments ToMsg` in subscriptions, actions with `Live.attempt ToMsg (name arguments)`.";
                  "## Widget";
                  "```elm\n" ^ Library.widget ^ "```";
                  "## Bus";
                  "```elm\n" ^ Library.bus ^ "```";
                  "## Feed";
                  "```elm\n" ^ Library.feed ^ "```";
                  "## Auto";
                  "Start every widget from Auto, then customise it. `main = Auto.feed \"Atlassian sites\" (Jira.getAccessibleAtlassianResourcesFeed (Encode.object []))` draws any source with no view to write: a list of flat objects as a table, a list of {time, value} as a line chart, an object as key-value pairs and metrics, nested objects as an accordion, status-like fields as tags, {error} as an error notification. `Auto.tool \"Outline\" [ Auto.required (Auto.text \"path\" \"src/x.ml\") ] Lsp.lspDocumentSymbolsFeed` adds a live form for the arguments (Auto.text, query, number, toggle, choice, values, json). `Auto.across \"Problems\" \"path\" [ \"src/a.ml\" ] [] Lsp.lspDiagnosticsFeed` merges one source per value of an argument. `Auto.action \"Title\" [ ... ] Jira.transitionJiraIssue` runs a changing tool by hand. `Auto.bus \"Agents\" \"agents\"` draws a Bus source. Inside your own view, `Auto.view value` draws any Decode.Value. When that is not enough, decode the fields you need and compose Widget patterns yourself.";
                  "```elm\n" ^ Library.auto ^ "```";
                ]
               @ debugging
               @ [ "## Integrations" ]
               @ modules)))
    end;
    Integration.Hub.generation t.hub
  in
  let attended () =
    Integration.Hub.attend t.hub
      (match (Display.presence t.display, Hashtbl.length t.watchers) with Unattended, 0 -> Unwatched | (Attended | Unattended), _ -> Watched)
  in
  attended ();
  let rec loop seen generation =
    attended ();
    Lwt.bind
      (Lwt.pick
         [
           Lwt.map ignore (Log.after t.log seen);
           Integration.Hub.changed t.hub;
           Lwt_condition.wait t.focused;
           Thoughts.changed t.thoughts;
           Lwt_condition.wait t.woken;
           Display.sighted t.display;
           Lwt_unix.sleep 0.7;
         ])
      (fun () ->
        t.commands <- Project_command.hosted t.hub ~project:t.project t.commands;
        (let at = Unix.gettimeofday () in
         Hashtbl.filter_map_inplace
           (fun name (shown : appearing) ->
             match shown with
             | { place = Appears_cover { seconds }; since; showing = Up } when at -. since > float_of_int seconds +. 1. ->
                 append t (Chat_vanished { widget = Widget_id name });
                 Some { shown with showing = Spent }
             | _ -> Some shown)
           t.appearing);
        let now = Log.last t.log and generation = briefed generation in
        Lwt.bind
          (Lwt_mutex.with_lock t.lock (fun () ->
               Lwt.map
                 (fun () ->
                   let sources =
                     Hashtbl.fold
                       (fun _ entry sources ->
                         match entry.built with
                         | Running running ->
                             Result.fold ~error:(fun _ -> sources)
                               ~ok:(List.fold_left (fun sources (l : Live.listening) -> l.source :: sources) sources)
                               (Live.listening running.live)
                         | Waiting _ | Broken _ -> sources)
                       t.entries
                       (List.concat (List.of_seq (Hashtbl.to_seq_values t.watchers)))
                   in
                   Hashtbl.filter_map_inplace (fun source kept -> if List.mem source sources then Some kept else None) t.digests;
                   Integration.Hub.keep t.hub sources)
                 (Lwt.bind (scan `Everything) draw)))
          (fun () -> loop now generation))
  in
  let restacked () =
    Lwt.catch
      (fun () ->
        Lwt_mutex.with_lock t.lock (fun () ->
            let keys = List.concat_map (fun pack -> List.map (fun viewer -> (pack, viewer)) (Layers.Stack.Owner :: t.workspace.viewers ())) t.workspace.starters in
            let wanted_now = List.filter (wanted t) keys in
            List.iter
              (fun key -> if not (List.mem_assoc key t.stacked) then t.stacked <- t.stacked @ [ (key, ref (fresh_stack None)) ])
              wanted_now;
            Lwt_list.iter_s (restack_pack t) (List.filter (fun (key, _) -> List.mem key wanted_now) t.stacked)))
      (fun exn ->
        Telemetry.Log.write Error "workspace.restack_failed" [ ("teaide.report", `String (Printexc.to_string exn)) ];
        Lwt.return_unit)
  in
  let rec watched () = Lwt.bind (Lwt.pick [ Lwt_unix.sleep 0.1; Lwt_condition.wait t.poked ]) (fun () -> Lwt.bind (restacked ()) watched) in
  Lwt.bind (restacked ()) (fun () ->
      Lwt.async watched;
      Lwt.bind (Lwt_mutex.with_lock t.lock (fun () -> Lwt.bind (scan `Apps) draw)) (fun () ->
          let connected = Lwt.map (fun () -> `Connected) (Integration.Hub.connected t.hub) in
          let rec early seen =
            Lwt.bind
              (Lwt.choose [ connected; Lwt.map (fun () -> `Woken) (Lwt.pick [ Lwt.map ignore (Log.after t.log seen); Display.sighted t.display ]) ])
              (function
                | `Connected -> loop (Log.last t.log) (-1)
                | `Woken ->
                    let now = Log.last t.log in
                    Lwt.bind (Lwt_mutex.with_lock t.lock draw) (fun () -> early now))
          in
          early (Log.last t.log)))

let steps_of (path : Yojson.Safe.t) =
  match path with
  | `List items ->
      List.fold_right
        (fun item rest ->
          Option.bind rest (fun rest ->
              match item with
              | `Int index -> Some (Wire.Index index :: rest)
              | `String key -> Some (Wire.Key key :: rest)
              | _ -> None))
        items (Some [])
  | _ -> None

let delivered ?(drawing = Visible) t ~audience ~widget ~version ~path ~arguments ~reply =
  let (Protocol.Widget_id name) = widget in
  let problem problem = reply (Protocol.Problem { problem }) in
  let steps = steps_of path in
  Telemetry.Span.lwt
    ~measure:{ histogram = Widget_update; attributes = [ ("teaide.widget", `String name); ("teaide.cause", `String "event") ] }
    Entry "widget.update"
    [ ("teaide.widget", `String name); ("teaide.cause", `String "event") ]
  @@ fun _ ->
  Lwt.bind
    (Lwt_mutex.with_lock t.lock (fun () ->
         Lwt.bind (t.refresh_rights ()) @@ fun () ->
         match (Hashtbl.find_opt t.entries name, steps) with
         | Some ({ built = Running running; _ } as entry), Some steps -> (
             let rejected error = Lwt.map (fun () -> None) (problem (Widget_rejected_event { widget; failure = failure error })) in
             match Renders.message running.renders running.live ~version steps arguments with
             | Gone ->
                 (match audience with Probe { nothing_there; _ } -> nothing_there () | Nobody | Person _ -> ());
                 Lwt.return_none
             | Refused error -> rejected error
             | Message message ->
                 Result.fold ~error:rejected
                   ~ok:(fun updated -> Lwt.map (fun tasks -> Some (running.program, running.manifest, tasks)) (advanced ~drawing t name (entry, running) (Ok updated)))
                   (Live.updated running.live message))
         | _, None -> Lwt.map (fun () -> None) (problem (Widget_path_unreadable { widget }))
         | _ -> Lwt.map (fun () -> None) (problem (Widget_not_running { widget }))))
    (Option.fold ~none:Lwt.return_unit ~some:(fun (program, manifest, tasks) -> performed ~drawing { (bus t name manifest) with audience } program 64 tasks))

let event t ~by ~runs ~widget ~version ~path ~text ~reply =
  let deliver audience = delivered t ~audience ~widget ~version ~path ~arguments:(Option.fold ~none:[] ~some:(fun text -> [ Value.V_string text ]) text) ~reply in
  let (Protocol.Widget_id name) = widget in
  match List.rev (match path with `List steps -> steps | _ -> []) with
  | `String "onTick" :: _ -> (
      match Clock.ticked (Option.value ~default:Clock.idle (Hashtbl.find_opt t.clocks name)) ~sight:(Display.shown t.display widget) ~at:(Unix.gettimeofday ()) with
      | Held (Too_soon | Unseen | Busy) -> Lwt.return_unit
      | Let_in busy ->
          Hashtbl.replace t.clocks name busy;
          Lwt.finalize
            (fun () -> deliver Nobody)
            (fun () ->
              Hashtbl.replace t.clocks name (Clock.taken (Option.value ~default:busy (Hashtbl.find_opt t.clocks name)));
              Lwt.return_unit))
  | _ -> deliver (Person { by; control = path; reply; runs })

let pointer t ~by ~runs ~widget ~version ~path ~(pointer : Protocol.pointer) ~reply =
  delivered t ~audience:(Person { by; control = path; reply; runs }) ~widget ~version ~path
    ~arguments:[ Canvas.pointer (match pointer.press with Press_down -> Canvas.Down | Press_up -> Up | Press_move -> Move) ~x:pointer.x ~y:pointer.y ]
    ~reply

let captured t ~take step = Clips.Takes.captured t.log ~session:t.session ~config:t.workspace.config ~take step

let watch t ~sources ~reply =
  let number = !(t.watcher) in
  incr t.watcher;
  Hashtbl.replace t.watchers number sources;
  let rec followed sent =
    let seen = Log.last t.log in
    let read = Integration.Hub.read t.hub sources in
    let found, woken =
      match List.filter (fun source -> not (List.mem_assoc source read)) sources with
      | [] -> (read, [])
      | _ :: _ -> (read @ rows t, [ Lwt.map ignore (Log.after t.log seen) ])
    in
    let fresh =
      List.filter_map
        (fun source ->
          Option.bind (List.assoc_opt source found) (function
            | `Null -> None
            | value when List.assoc_opt source sent = Some value -> None
            | value -> Some (source, value)))
        sources
    in
    Lwt.bind (Lwt_list.iter_s (fun (source, value) -> reply (Protocol.Source_changed { source; value })) fresh) (fun () ->
        Lwt.bind
          (Lwt.pick (Integration.Hub.changed t.hub :: Lwt_unix.sleep 3. :: woken))
          (fun () -> followed (fresh @ List.filter (fun (source, _) -> not (List.mem_assoc source fresh)) sent)))
  in
  Lwt.finalize
    (fun () -> followed [])
    (fun () ->
      Hashtbl.remove t.watchers number;
      Lwt.return_unit)

let view t ~call ~value ~reply =
  let open Lwt_result.Syntax in
  let bus = { rows = [ ("teaide.view", value) ]; host = t; audience = Nobody; widget = Protocol.Widget_id "TeaideView"; manifest = Manifest.declared [] [] } in
  Lwt.bind
    (let* program = Lwt.return (Lazy.force t.viewer) in
     let* live, tasks = Lwt.return (Result.map_error failure (Live.started program { Value.module_name = "TeaideView"; name = "main" })) in
     let* live = settled bus program live tasks in
     let* listens = Lwt.return (Result.map_error failure (Live.listening live)) in
     let* live =
       Lwt_list.fold_left_s
         (fun live (listening : Live.listening) ->
           Lwt_result.bind (Lwt.return live) (fun live ->
               settled bus program live [ listening.task ]))
         (Ok live) listens
     in
     Lwt.return (Result.bind (Result.map_error failure (Live.drawn live)) displayed))
    (fun drawn ->
      reply
        (Result.fold
           ~ok:(fun tree -> Protocol.Auto_viewed { call; tree })
           ~error:(fun failure -> Protocol.Problem { problem = View_failed { call; failure } })
           drawn))

let focus t ~path =
  t.active := path;
  Lwt_condition.broadcast t.focused ();
  Lwt.return_unit

let present t people =
  if not (Yojson.Safe.equal !(t.people) people) then begin
    t.people := people;
    Lwt_condition.broadcast t.focused ()
  end

let entered t ~session =
  t.presence <- Chat_api.Presence.entered t.presence session ~at:(Unix.gettimeofday ());
  Lwt_condition.broadcast t.focused ();
  Lwt.return_unit

let active t =
  t.stay <- Chat_api.Stay.beat t.stay ~at:(Unix.gettimeofday ());
  Lwt_condition.broadcast t.focused ();
  Lwt.return_unit

let handed t ~widget ~subject =
  let (Protocol.Widget_id name) = widget in
  Hashtbl.replace t.handed name subject;
  append t (Chat_handed { widget; subject });
  Lwt_condition.broadcast t.focused ();
  Lwt.return_unit

let poke t = Lwt_condition.broadcast t.poked ()
let drop t ~widget = append t (Widget_dropped { widget; config = Some (Config_folder.id t.own) })

let restore t ~widget ~reply =
  let (Protocol.Widget_id name) = widget in
  let refused report = reply (Protocol.Problem { problem = Widget_unrestorable { widget; report } }) in
  let file path =
    match Filename.basename path = name ^ ".elm" with
    | false -> None
    | true -> ( match In_channel.with_open_bin path In_channel.input_all with text -> Some text | exception Sys_error _ -> None)
  in
  match
    ( Layer.Name.parsed name,
      Option.bind
        (List.find_opt (fun (hosted : Rows.hosted) -> hosted.name = name) (Rows.fold (Log.since t.log 0)).hosted)
        (fun (hosted : Rows.hosted) -> Option.fold ~none:(Option.bind hosted.place.path file) ~some:Option.some hosted.place.source) )
  with
  | None, _ -> refused ("not a widget name: " ^ name)
  | Some _, None -> refused ("neither the journal nor another folder keeps the source of " ^ name)
  | Some parsed, Some source ->
      let layer = Layer.personal ~config:(Config_folder.folder t.own) ~project:t.project in
      Lwt.bind (Layer.written layer parsed source) (function
        | Error (`Layer report) -> refused report
        | Ok () ->
            poke t;
            reply (Protocol.Info { info = Widget_restored { widget; path = Layer.file layer parsed } }))
let thoughts t = t.thoughts

let programs t =
  Hashtbl.fold
    (fun name entry programs ->
      {
        Self.Catalogue.module_name = name;
        doc = entry.doc;
        accepts = entry.accepts;
        tree = (match entry.built with Running { view = Current drawn | Behind drawn; _ } -> Result.to_option (displayed drawn.value) | Waiting _ | Broken _ -> None);
      }
      :: programs)
    t.entries []

let desktop t =
  Option.bind (List.nth_opt t.stacked 0) (fun (_, stacked) ->
      Option.bind !stacked.found (fun stack ->
          Option.bind (Hashtbl.find_opt t.entries (Layers.Stack.surface stack)) (fun entry ->
              match entry.built with
              | Running running -> Option.bind (Result.to_option (Live.drawn running.live)) (fun value -> Result.to_option (Layers.Desktop.of_wire (Wire.json value)))
              | Waiting _ | Broken _ -> None)))

let preview (t : t) ~scope ~source =
  Lwt_mutex.with_lock t.lock (fun () ->
      match Option.bind (List.nth_opt t.stacked 0) (fun (_, stacked) -> !stacked.found) with
      | None -> Lwt.return_error (`Preview No_stack)
      | Some stack -> (
          match Layers.Stack.target { config = t.workspace.config; project = t.project; pack = stack.pack; starter = stack.starter.path; viewer = stack.viewer } scope with
          | Error (`Stack (Layers.Stack.Not_proposable scope)) -> Lwt.return_error (`Preview (Unproposable scope))
          | Error (`Stack (Layers.Stack.Starter_unreadable _ | Layers.Stack.Unsettled _)) -> Lwt.return_error (`Preview No_stack)
          | Ok path ->
              let proposed = Layers.Stack.replaced stack ~scope ~path ~source in
              let name = Layers.Stack.surface stack in
              let integrations =
                List.filter_map (function Device.Hosted hosted -> Some hosted.name | Device.Api api -> Some (Api.name api) | _ -> None) (devices t)
              in
              let called text =
                List.filter_map
                  (fun line ->
                    match String.split_on_char ' ' (String.trim line) with
                    | "import" :: module_name :: _ when List.mem module_name integrations -> Some (Protocol.May_call { integration = module_name })
                    | _ -> None)
                  (String.split_on_char '\n' text)
              in
              let running =
                Option.value
                  ~default:{ Layers.Desktop.views = []; layouts = []; status = []; header = []; commands = []; keys = []; rules = [] }
                  (Option.bind (Hashtbl.find_opt t.entries name) (fun entry ->
                       match entry.built with
                       | Running running -> Option.bind (Result.to_option (Live.drawn running.live)) (fun value -> Result.to_option (Layers.Desktop.of_wire (Wire.json value)))
                       | Waiting _ | Broken _ -> None))
              in
              let earlier =
                Option.fold ~none:"" ~some:(fun (layer : Layers.Stack.layer) -> layer.source) (List.find_opt (fun (layer : Layers.Stack.layer) -> layer.path = path) stack.layers)
              in
              Lwt.bind (candidate t name (Layers.Stack.modules stack (Layers.Stack.size stack))) @@ fun current ->
              let before = Result.fold ~ok:snd ~error:(fun _ -> running) current in
              Lwt.map
                (function
                  | Error failure -> Error (`Preview (Unbuilt failure))
                  | Ok (_, after) ->
                      let had = Layers.Desktop.capabilities before @ called earlier in
                      Ok
                        {
                          path;
                          changes = Layers.Desktop.changes ~before ~after;
                          before = Layers.Desktop.facts before;
                          after = Layers.Desktop.facts after;
                          capabilities =
                            List.filter (fun capability -> not (List.mem capability had)) (List.sort_uniq compare (Layers.Desktop.capabilities after @ called source));
                        })
                (candidate t name (Layers.Stack.modules proposed (Layers.Stack.size proposed)))))

type sighting = { tree : Yojson.Safe.t; sources : (string * answer) list; pressed : Yojson.Safe.t -> string option -> sighting option }
and answer = Gave_items | Gave_none | Gave_state | Unanswered

let rec seen live ~sources =
  Option.bind (Result.to_option (Live.drawn live)) (fun value ->
      Option.map
        (fun tree ->
         {
           tree;
           sources;
           pressed =
             (fun path text ->
               Option.bind (steps_of path) (fun steps ->
                   Option.bind
                     (Result.to_option
                        (Result.bind
                           (Live.message live ~view:value steps (Option.fold ~none:[] ~some:(fun text -> [ Value.V_string text ]) text))
                           (Live.updated live)))
                     (fun (pressed, _) -> seen pressed ~sources)));
         })
        (Result.to_option (displayed value)))

let sighted t (Protocol.Widget_id name) ~patience =
  let deadline = Unix.gettimeofday () +. patience in
  let rec look () =
    let late = Unix.gettimeofday () > deadline in
    match Hashtbl.find_opt t.entries name with
    | Some { built = Waiting _ | Broken _; _ } -> Lwt.return_none
    | None when late -> Lwt.return_none
    | Some { built = Running running; _ } -> (
        let sources = Result.fold ~ok:(List.map (fun (listening : Live.listening) -> listening.source)) ~error:(fun _ -> []) (Live.listening running.live) in
        let bus = bus t name running.manifest in
        let answered source =
          match (List.mem_assoc source running.fed, Option.map (Derived.read (Derived.Lenient.list_of_json Fun.id)) (data bus source)) with
          | false, _ -> (source, Unanswered)
          | true, Some (Ok []) -> (source, Gave_none)
          | true, Some (Ok (_ :: _)) -> (source, Gave_items)
          | true, (Some (Error _) | None) -> (source, Gave_state)
        in
        let answers = List.map answered sources in
        match (List.exists (fun (_, answer) -> answer = Unanswered) answers, late) with
        | false, _ | true, true -> Lwt.return (seen running.live ~sources:answers)
        | true, false -> Lwt.bind (Lwt_unix.sleep 0.25) look)
    | None -> Lwt.bind (Lwt_unix.sleep 0.25) look
  in
  look ()

type frame = { tree : Yojson.Safe.t; parts : Protocol.widget_part list; version : int }

let frame running =
  let (Current drawn | Behind drawn) = running.view in
  Result.map (fun tree -> { tree; parts = drawn.looks.parts; version = drawn.version }) (displayed drawn.value)

let framed t (Protocol.Widget_id name) ~path ~source =
  let key = Some (path, Digest.string source) in
  let read () =
    Option.bind (Hashtbl.find_opt t.entries name) (fun entry ->
        match entry.source with
        | None -> Some (Error Protocol.Name_taken)
        | Some _ when entry.source <> key -> None
        | Some _ ->
          match entry.built with
          | Running running -> Some (frame running)
          | Broken failure -> Some (Error failure)
          | Waiting _ -> None)
  in
  let rec awaited () =
    match read () with
    | Some result -> Lwt.return result
    | None -> Lwt.bind (Duration.sleep (Duration.of_ms 100)) awaited
  in
  Duration.timeout (Duration.of_seconds 15.) ~late:(Error (Protocol.Crashed { report = "The widget did not draw a frame." })) (awaited ())

type probe = Delivered | Needs_person | Nothing_there

let acted t ~widget ~version ~path ~text ~question =
  let problem = ref None in
  let outcome = ref Delivered in
  let reply = function
    | Protocol.Problem { problem = failed } -> problem := Some failed; Lwt.return_unit
    | _ -> Lwt.return_unit
  in
  Lwt.map (fun () -> Option.fold ~none:(Ok !outcome) ~some:Result.error !problem)
    (delivered ~drawing:Always t ~audience:(Probe { needs_person = (fun () -> outcome := Needs_person); nothing_there = (fun () -> outcome := Nothing_there); question }) ~widget ~version:(Some version) ~path
       ~arguments:(Option.fold ~none:[] ~some:(fun text -> [ Value.V_string text ]) text) ~reply)

let reaches t (Protocol.Widget_id name) = Option.value ~default:Display.Sent (Hashtbl.find_opt t.reach name)

let checked (t : t) ~folder : Scaffold.state =
  let broken code report = Scaffold.Broken { code; report } in
  match In_channel.with_open_bin (Filename.concat folder "app.json") In_channel.input_all with
  | exception Sys_error report -> broken "unreadable" report
  | text -> (
      match Apps.App.parse text with
      | Error (`App error) -> broken "unreadable" (Apps.App.explained error)
      | Ok app -> (
          let name = fst app.entries in
          let modules =
            List.filter_map
              (fun file ->
                match (Filename.extension file, In_channel.with_open_bin (Filename.concat folder file) In_channel.input_all) with
                | ".elm", source -> Some (Filename.remove_extension file, source)
                | _, _ -> None
                | exception Sys_error _ -> None)
              (match Sys.readdir folder with exception Sys_error _ -> [] | files -> List.sort compare (Array.to_list files))
          in
          let sources = libraries (List.map snd modules) @ modules in
          match
            ( Manifest.within app.rights Granted (devices t) (List.map snd sources),
              compiled ~folder:t.workspace.compiled (devices t) sources ~entries:[ { Value.module_name = name; name = "main" } ] )
          with
          | Error (`Manifest ({ imported; right } : Manifest.missing)), _ -> broken "right_missing" (imported ^ " needs " ^ right ^ " in app.json")
          | Ok _, Error report -> broken "compile_failed" report
          | Ok _, Ok _ -> (
              match Option.map (fun entry -> entry.built) (Hashtbl.find_opt t.entries name) with
              | Some (Running _) -> Scaffold.Running
              | Some (Waiting _) | None -> Loading
              | Some (Broken failure) ->
                  broken (failure_code failure)
                    (match failure with
                    | Compile_failed { report } | Crashed { report } | Interpreter_stuck { report } | Too_large { report } | Misshaped { report } -> report
                    | other -> failure_code other))))
