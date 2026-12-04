(** What the core sees now besides the journal, for the self map (docs/self.md): the views, commands and layouts the
    owner's workspace program draws, the programs that run, the packs, the integrations, the files the git working
    tree has changed (read again at most every two seconds), who is here and what each has open, the person's focus
    (the last object a view presented that they focused, or the active file), and the person's layer
    ([<config>/workspace/settings.json], key [self]). *)

type t

val create : project:string -> config:string -> packs:string list -> t
val presence : t -> Collab.Room.presence list -> unit
val focused_file : t -> string option -> unit
val focused_ref : t -> string option -> unit
val read : t -> host:Widgets.Host.t -> hub:Integration.Hub.t -> machines:Machines.Registry.t -> layouts:string list -> Self.Catalogue.seen
