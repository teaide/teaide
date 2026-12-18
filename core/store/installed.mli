(** The apps installed for the person (docs/store.md, "Install, update, uninstall"): each in
    [<config>/apps/<name>/], its files in [app/], its data in [data/] ({!Storage}), its server's secrets in [secrets/]
    and what was installed in
    [install.json]: the version, the content hash, the seal's verdict, where it came from, and the rights the person
    agreed to. The widget host loads every [app/] folder like any app. *)

(** The rights the person agreed to when the app was installed or last grew, as the consent card listed them; an app
    installed with no one asked runs as its author's standing allows. *)
type grant = Consented of string list | Unasked

type t = private { app : Apps.App.t; hash : Package.Hash.t; verdict : Verdict.t; source : string; grant : grant; at : float }

(** What uninstalling does with the app's data. *)
type data = Keep_data | Delete_data

val data_of_json : Yojson.Basic.t -> data
val data_to_json : data -> Yojson.Basic.t
val data_jsonschema : Yojson.Basic.t

type error =
  | Refused of Verdict.mismatch
  | Already of string  (** That app is installed already: update it instead. *)
  | Absent of string
  | Not_newer of { installed : string; given : string }
  | Unwritable of { path : string; report : string }

(** The folder an installed app's files are loaded from. *)
val code : config:string -> Apps.App.Name.t -> string

(** The folder an installed app's secrets are kept in, one file per secret, readable only by the person: beside its
    data, never bound into its handle, and removed with the app. *)
val secrets : config:string -> Apps.App.Name.t -> string

(** Every [app/] folder under [<config>/apps]. *)
val folders : config:string -> string list

val all : config:string -> t list
val find : config:string -> Apps.App.Name.t -> t option

val install : config:string -> Package.t -> Verdict.t -> source:string -> grant -> (t, [> `Installed of error ]) result

(** Replaces an installed app's files with a newer package's; its data stays. *)
val update : config:string -> t -> Package.t -> Verdict.t -> source:string -> grant -> (t, [> `Installed of error ]) result

val remove : config:string -> t -> data -> (unit, [> `Installed of error ]) result

(** The journal line of each step, as the core's journal and [<config>/apps]'s own record them. *)
val installed : t -> Protocol.body
val updated : from:t -> t -> grown:string list -> Protocol.body
val removed : t -> data -> Protocol.body

val explained : error -> string
