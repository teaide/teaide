(** The workspace program's stack (docs/os.md §2.2, §2.5): the starter (a pack's desktop module exposing [starter]),
    then the layers of the organization, its teams, the person's role, the project, the person and the person in
    this project, each a module exposing [layer]; the program the core writes to apply them in order; how the stack
    falls back when one does not build; what every program of it is told ([workspace.context]).

    Where they live, until packs and org workspaces come from git (OS-6): the organization's workspace checkout is
    [<config>/org/] ([Org.elm], [teams/*.elm], [roles/<Role>.elm] for the role named in [<config>/profile.json]),
    the project's [.teaide/workspace/] ([Project.elm] first), the person's [<config>/workspace/] ([Personal.elm]
    first, then saved layouts: a layout saved over another starter pack, [<OtherPack>Layout…], is left out), the person's in this project [<config>/projects/<project>/] ([PersonalHere.elm]
    first). [<config>] is [$TEAIDE_CONFIG], else [$XDG_CONFIG_HOME/teaide], else [~/.config/teaide]. A module of
    those folders that does not expose [layer] is a helper its scope's layers may import. Each folder's
    [settings.json] holds that scope's settings (the starter's beside it in its pack), and [<config>/org/policy.json]
    the organization's locks. Module names teagent keeps for itself ([Person], [Model], [Agent], [Live]…) are not
    available, which is why the person's main layers are [Personal] and [PersonalHere].

    The person's folder in a project is [<name>-<eight hex of a digest of the project's path>] ([project_id]). The
    program the core writes is the module [<Starter>Workspace], the surface the desktop is drawn on ([surface]);
    [modules t k] are the starter, the first [k] layers, their scopes' helpers and that program. [target] is where a
    proposal for a scope is written (its main file), [replaced] the stack with a layer's file given a new source
    (added in its scope when new). [resolve] builds the whole stack; when it does not build, it finds the longest
    prefix that does (the layer above it broke the stack, with the failure of the prefix one longer) and runs the
    last good stack, else that prefix; [attempt k] builds the starter and the first [k] layers. When the failure
    names the layer that broke ([blamed]; [named] reads the lowest from a compiler's report, a helper standing for
    its scope's first layer) and the last good stack builds, nothing else is built. [built_in] is the starter alone
    from the source the core keeps, at the place its file was looked for: what runs when no starter file is found or
    none builds. [context] is what
    [workspace.context] tells every program of the stack: the mode, each layer with its state, the settings. *)

(** A module of the stack: its scope, its file, its module name and its source. *)
type layer = private { scope : Protocol.layer_scope; path : string; module_name : string; source : string }

(** Whose desktop it is (docs/os.md OS-4): the core's owner, whose role comes from [<config>/profile.json] and whose
    layers are [<config>/workspace/] and [<config>/projects/<project>/]; or another person of the roster, with the
    role layer the roster gives them and their layers in [<config>/people/<handle>/workspace/] and
    [<config>/people/<handle>/projects/<project>/]. A person's layers never reach another person's desktop. *)
type viewer = Owner | Member of { handle : string; layer : string option }

type t = private {
  pack : string;  (** The starter's pack. *)
  viewer : viewer;
  starter : layer;
  layers : layer list;  (** From the bottom of the stack up. *)
  helpers : layer list;
  settings : Yojson.Safe.t Settings.t;  (** Every scope's settings, the higher over the lower. *)
  locks : Yojson.Safe.t Settings.t;
}

(** Where to look: the person's TeaIDE folder, the project, and the starter pack's name and file. *)
type places = { config : string; project : string; pack : string; starter : string; viewer : viewer }

type error =
  | Starter_unreadable of { path : string; report : string }
  | Not_proposable of Protocol.layer_scope  (** It changes through review in its own repository. *)
  | Unsettled of Settings.error

(** How a layer stands in the running desktop. *)
type state =
  | On
  | Kept of string  (** Its file does not build (the report); its last good version runs. *)
  | Broken of string  (** Its file does not build (the report) and no good version of it runs. *)
  | Above of string  (** A layer under it (by path) does not build, so the stack fell back below that one. *)
  | Safe_mode

(** Which part of the stack does not build. *)
type culprit = Starter_broke | Layer_broke of int  (** The layer at this index, from the bottom. *)

(** What became of a build of the stack. *)
type ('a, 'f) outcome =
  | Built of 'a
  | Kept_last_good of { running : 'a; culprit : culprit; failure : 'f }  (** The last good stack runs. *)
  | Fell_back of { running : 'a; prefix : int; failure : 'f }  (** The stack runs up to the layer at [prefix], which broke. *)
  | Unbuilt of 'f  (** Not even the starter builds, and no last good stack does. *)

val config : unit -> string
val person : config:string -> string

(** The folder of a viewer's own layers. *)
val folder : config:string -> viewer -> string

(** What names a viewer's program apart: [""] for the owner, the handle in camel case for another person. *)
val suffix : viewer -> string

val project_id : string -> string

val discover : places -> (t, [> `Stack of error ]) result
val built_in : places -> source:string -> t
val size : t -> int

val surface : t -> string

val modules : t -> int -> (string * string) list

val entries : t -> int -> Protocol.layer_entry list
val digest : t -> Digest.t

val target : places -> Protocol.layer_scope -> (string, [> `Stack of error ]) result

val replaced : t -> scope:Protocol.layer_scope -> path:string -> source:string -> t

val resolve :
  layers:int ->
  attempt:(int -> ('a, 'f) result Lwt.t) ->
  last_good:(unit -> ('a, 'f) result Lwt.t) option ->
  blamed:('f -> int option) ->
  ('a, 'f) outcome Lwt.t

val named : t -> string -> int option

val states : t -> Protocol.stack_mode -> ('a, 'f) outcome -> report:('f -> string) -> (layer * state) list

val context : t -> Protocol.stack_mode -> (layer * state) list -> Yojson.Safe.t

val to_json : t -> Yojson.Safe.t
val of_json : Yojson.Safe.t -> (t, [> `Derived of Derived.fault ]) result
