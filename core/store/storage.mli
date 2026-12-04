(** An app's own data folder, [<config>/apps/<name>/data/] (docs/store.md, "App storage"), like an Android or macOS app
    container: bound as [/data] in that app's own OS only, kept across reloads and updates, held to a quota. *)

type t

val of_app : config:string -> Apps.App.Name.t -> t
val folder : t -> string

(** A file's place under the folder: names joined by [/], none empty, [.] or [..], no NUL or backslash. *)
module Path : sig
  type t

  val of_string : string -> t option
  val to_string : t -> string
end

(** How many bytes an app may keep: 64 MiB unless [store.quota] (MiB, for every app) or [store.quotas.<name>]
    in the person's settings says otherwise. *)
module Quota : sig
  type t = private Bytes of int

  val default : t
  val of_settings : config:string -> Apps.App.Name.t -> t
  val of_bytes : int -> t option
end

type error = Over_quota of { quota : Quota.t; needed : int } | Escapes of string | Unwritable of string

(** The file's place on disk, when no link on the way leads out of the folder. *)
val located : t -> Path.t -> (string, [> `Storage of error ]) result

val written : t -> Quota.t -> Path.t -> string -> (unit, [> `Storage of error ]) result
val removed : t -> Path.t -> (unit, [> `Storage of error ]) result
val files : t -> (Path.t * string) list
val used : t -> int

(** The OS with the folder bound as [/data] and a handle [data] that reads and writes it. *)
val bound : t -> Os.t -> (Os.t, [> `Storage of error ]) result

val explained : error -> string
