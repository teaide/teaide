(** An app's manifest, [app.json] (docs/apps.md): what the app is, who made it, the rights it asks for and its entry
    modules. It is parsed once at the boundary; a value of [t] is a manifest that holds together. *)

(** An app's name: lowercase words of letters and digits joined by single hyphens, starting with a letter, at most 40
    characters, such as [star-field]. *)
module Name : sig
  type t

  val of_string : string -> t option
  val to_string : t -> string

  val module_name : t -> string
end

(** A version as [major.minor.patch]. *)
module Version : sig
  type t = private { major : int; minor : int; patch : int }

  val make : major:int -> minor:int -> patch:int -> t option
  val of_string : string -> t option
  val to_string : t -> string
end

(** What an app provides (docs/apps.md, "What an app is"). *)
module Kind : sig
  type t = View | Canvas | Server | Filesystem | Agent | Layer | Game

  val all : t list
  val of_string : string -> t option
  val to_string : t -> string
  val of_json : Yojson.Basic.t -> t
  val to_json : t -> Yojson.Basic.t
  val t_jsonschema : Yojson.Basic.t
end

(** The scheme a server or filesystem app answers, and the folder [/<scheme>] it is mounted as: lowercase letters and
    digits starting with a letter, at most 40 characters, such as [recipes]. *)
module Scheme_name : sig
  type t

  val of_string : string -> t option
  val to_string : t -> string
end

(** The MCP server an app brings (docs/store.md, "MCP apps"): a package pinned to one version, started like a
    project's integration from the app's own data folder, or a server its vendor runs, reached at an https address;
    and what it reaches, as its consent card says. *)
module Server : sig
  type registry = Npm | Pypi

  (** Where the server's program reaches on the network. *)
  type reach = Nowhere | Anywhere | Only of string * string list

  type browser = No_browser | Headless_browser

  (** Where the server's program keeps files: nowhere, or the app's own data folder. *)
  type files = No_server_files | Own_data

  (** A program from a registry that runs on this machine as the person. *)
  type local = {
    registry : registry;
    package : string;  (** Such as [@playwright/mcp] or [mcp-server-time]. *)
    version : Version.t;  (** The one version it runs. *)
    args : string list;
    secrets : string list;  (** Variables the person gives once, set in its environment and kept in the app's own folder. *)
    uses : string list;  (** The person's own sign-in folders it reads, such as [~/.aws]. *)
    network : reach;
    browser : browser;
    files : files;
  }

  (** How a remote server knows the person. *)
  type sign_in =
    | Oauth  (** They sign in in the browser (OAuth 2.1 with PKCE); the tokens stay in the app's own folder. *)
    | Token of string  (** A token they give once, asked for as this variable and sent as a bearer. *)
    | Anonymous

  (** A server its vendor runs, reached over MCP's Streamable HTTP. *)
  type remote = { url : string; host : string; sign_in : sign_in }

  type program = Local of local | Remote of remote

  type t = private { name : Name.t;  (** The integration it serves as; its module is the name in CamelCase. *) program : program }

  val registry_name : registry -> string
end

(** Why an [app.json] was refused. *)
type error =
  | Not_json of string
  | Missing of string  (** A field that must be there. *)
  | Unknown of string  (** A field app.json does not have. *)
  | Misshaped of { field : string; expected : string }
  | Repeated of { field : string; value : string }

(** What an app claims of the person's chats (board K, the Chat API). *)
module Chat : sig
  (** A subject it opens from a line, and the view it opens as. *)
  type opener = { subject : Protocol.subject_kind; view : string option }

  (** A subject it previews in the thread, which links, and how tall. *)
  type preview = { subject : Protocol.subject_kind; matching : string option; height : Chat_api.Height.t }

  (** Whether it listens to the chats, and with their words or without. *)
  type listening = Deaf | Listening of { events : Chat_api.Activity.listen * Chat_api.Activity.listen list; reading : Chat_api.Activity.reading }

  (** What it may do back in a chat. *)
  type act = Say | Rule_changes

  type t = private {
    opens : opener list;
    previews : preview list;
    listening : listening;
    appears : Chat_api.Appearance.place list;  (** Each place once; nothing appears while this is empty. *)
    acts : act list;
  }

  val none : t

  val make :
    opens:opener list ->
    previews:preview list ->
    listening:listening ->
    appears:Chat_api.Appearance.place list ->
    acts:act list ->
    (t, [> `App of error ]) result
end

(** Whether an app may reach the network, and where. *)
type network = No_network | Hosts of string * string list

(** Whether an app may touch the project's files: none, read them, or read and change them. *)
type files = No_files | Files of Handler.Ceiling.access

(** Whether an app may run commands. *)
type commands = No_commands | Commands

(** Whether an app may see who is here ([People.here]), and also make and revoke invite links as the person. *)
type people = No_people | See_people | Invite_people

(** Whether an app may see the owner's paired devices ([Phone.paired]), and also pair and unpair them as the person. *)
type devices = No_devices | See_devices | Pair_devices | Reach_devices

(** Whether an app may see this computer's TeaIDE account and its devices ([Cloud.account], [Cloud.devices]), and also
    sign it in and out and remove a device as the person. *)
type account = No_account | See_account | Sign_in_account

(** The rights an app asks for: each module once, each call once. *)
type rights = private {
  modules : (string * Handler.Ceiling.access) list;  (** [jira] reads, [api.Github] acts; [listen] for feeds. *)
  calls : string list;  (** Single calls by their full name, such as [teaide.open_file]. *)
  files : files;
  commands : commands;
  network : network;
  people : people;
  devices : devices;
  account : account;
}

type t = private {
  name : Name.t;
  title : string;
  version : Version.t;
  author : string;
  kinds : Kind.t * Kind.t list;
  scheme : Scheme_name.t option;  (** Present exactly when [kinds] holds [server] or [filesystem]. *)
  rights : rights;
  server : Server.t option;
  chat : Chat.t;
  bar : Chat_api.Bar.t;
  entries : string * string list;  (** The modules whose [main] runs, each a program of its own. *)
}

val rights :
  modules:(string * Handler.Ceiling.access) list ->
  calls:string list ->
  files:files ->
  commands:commands ->
  network:network ->
  people:people ->
  devices:devices ->
  account:account ->
  (rights, [> `App of error ]) result

val make :
  name:Name.t ->
  title:string ->
  version:Version.t ->
  author:string ->
  kinds:Kind.t * Kind.t list ->
  scheme:Scheme_name.t option ->
  rights:rights ->
  server:Server.t option ->
  chat:Chat.t ->
  bar:Chat_api.Bar.t ->
  entries:string * string list ->
  (t, [> `App of error ]) result

val of_json : Yojson.Safe.t -> (t, [> `App of error ]) result
val to_json : t -> Yojson.Safe.t
val parse : string -> (t, [> `App of error ]) result
val print : t -> string

val grants : rights -> Handler.Ceiling.grant list

(** The calls the people, devices and account sections grant: what only those sections grant, never [rights.modules]
    or [rights.calls]. *)
val sectioned : people -> devices -> account -> Handler.Ceiling.grant list

(** Every right as the consent card lists it, the server's and the chats' too. *)
val lines : t -> string list

val access : t -> Protocol.app_access

val explained : error -> string
