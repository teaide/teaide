(** The core-hosted [design] integration. [search] ranks the design data of the built-in [ui-ux-pro-max] skill;
    [screenshot] and [critique] draw a loopback page, a file of the caller's tree or a widget TeaIDE runs in a headless
    Chrome at the viewports asked for. Shots are kept in [.teaide/design/shots/] and logged as [design.shot], a
    critique as [design.critiqued], so the review shows both; every answer carries the marker that shows a shot to
    the model. *)

type t

(** Who calls: the person (the palette, widgets), or an agent, with its tree and the changes it has staged there. *)
type caller = Person | Agent of { agent : Protocol.agent_id; tree : string; staged : (string * string option) list }

val create : Log.t -> session:Protocol.session_id -> project:string -> data:string -> shell:string Lwt.t -> t
val serve : t -> caller -> tool:string -> Yojson.Safe.t -> (Yojson.Safe.t, Yojson.Safe.t) result Lwt.t
val host : t -> Integration.Hub.t -> (unit, [> `Hub of Integration.Hub.problem ]) result
val png : t -> string -> string option
