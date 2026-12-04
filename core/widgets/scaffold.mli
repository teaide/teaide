(** [teaide new app]: a folder with [app.json], an entry module made from the example of its kind
    ([examples/apps]) and a replay test, which the core then loads live like any app (docs/apps.md). *)

(** What to make: the app's name, the example it starts from and who made it. *)
type order = { name : Apps.App.Name.t; starter : Apps.Starter.t; author : string }

(** Why nothing was made. *)
type refusal =
  | Exists of string  (** The folder is there already. *)
  | Unwritable of { path : string; report : string }
  | Unmade of string  (** The example of the kind does not give an app, which its test catches first. *)

(** What was made: the app and its folder. *)
type made = { app : Apps.App.t; folder : string }

val write : order -> within:string -> (made, [> `Scaffold of refusal ]) result
val explained : refusal -> string

(** The core-hosted [apps] integration: its [new_app {name, kind}] tool, the palette's "New app" form and the agents'
    way to the same, writes the app into [within] for [author]. *)
val host : Integration.Hub.t -> within:string -> author:string -> (unit, [> `Hub of Integration.Hub.problem ]) result
