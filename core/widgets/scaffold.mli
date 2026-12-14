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

(** How an app's folder stands: its entry compiled and the core runs it, it compiled and waits to be loaded, or it is
    broken, with a code ([compile_failed], [right_missing], [unreadable] or a widget failure's) and the report. *)
type state = Running | Loading | Broken of { code : string; report : string }

val write : order -> within:string -> (made, [> `Scaffold of refusal ]) result
val explained : refusal -> string

(** What [new_app] takes: the app's name, not read yet, and the example it starts from, a panel unless it says. *)
type ordered = { name : string; kind : Apps.Starter.t }

val ordered_of_json : Yojson.Basic.t -> ordered
val ordered_to_json : ordered -> Yojson.Basic.t

(** The core-hosted [apps] integration, an agent's loop for writing a widget: [new_app {name, kind}] (the palette's
    "New app" form too) writes the app into [within] for [author], [write {app, file, text}] one of its files, and
    [check {app}] answers how it stands as [checked] tells it, waiting up to 15 s while it loads. *)
val host :
  Integration.Hub.t -> within:string -> author:string -> checked:(string -> state) -> (unit, [> `Hub of Integration.Hub.problem ]) result
