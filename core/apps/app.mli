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
end

(** The scheme a server or filesystem app answers, and the folder [/<scheme>] it is mounted as: lowercase letters and
    digits starting with a letter, at most 40 characters, such as [recipes]. *)
module Scheme_name : sig
  type t

  val of_string : string -> t option
  val to_string : t -> string
end

(** Whether an app may reach the network, and where. *)
type network = No_network | Hosts of string * string list

(** Whether an app may touch the project's files: none, read them, or read and change them. *)
type files = No_files | Files of Handler.Ceiling.access

(** Whether an app may run commands. *)
type commands = No_commands | Commands

(** The rights an app asks for: each module once, each call once. *)
type rights = private {
  modules : (string * Handler.Ceiling.access) list;  (** [jira] reads, [api.Github] acts; [listen] for feeds. *)
  calls : string list;  (** Single calls by their full name, such as [teaide.open_file]. *)
  files : files;
  commands : commands;
  network : network;
}

type t = private {
  name : Name.t;
  title : string;
  version : Version.t;
  author : string;
  kinds : Kind.t * Kind.t list;
  scheme : Scheme_name.t option;  (** Present exactly when [kinds] holds [server] or [filesystem]. *)
  rights : rights;
  entries : string * string list;  (** The modules whose [main] runs, each a program of its own. *)
}

(** Why an [app.json] was refused. *)
type error =
  | Not_json of string
  | Missing of string  (** A field that must be there. *)
  | Unknown of string  (** A field app.json does not have. *)
  | Misshaped of { field : string; expected : string }
  | Repeated of { field : string; value : string }

val rights :
  modules:(string * Handler.Ceiling.access) list ->
  calls:string list ->
  files:files ->
  commands:commands ->
  network:network ->
  (rights, [> `App of error ]) result

val make :
  name:Name.t ->
  title:string ->
  version:Version.t ->
  author:string ->
  kinds:Kind.t * Kind.t list ->
  scheme:Scheme_name.t option ->
  rights:rights ->
  entries:string * string list ->
  (t, [> `App of error ]) result

val of_json : Yojson.Safe.t -> (t, [> `App of error ]) result
val to_json : t -> Yojson.Safe.t
val parse : string -> (t, [> `App of error ]) result
val print : t -> string

val grants : rights -> Handler.Ceiling.grant list

val lines : rights -> string list

val explained : error -> string
