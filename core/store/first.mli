(** An installed app's first screen (board N, "connected"): for each vendor's official MCP server the Store ships, the
    read-only calls that fill it and how their answers read as rows. The one place that maps vendors' tools to rows,
    so what else lists what needs the person can read them the same way. GitHub's first screen is its own widget
    (GitHubKit), so it has none here. *)

(** A first screen: its title, a count in words such as "4 open", and its rows. *)
type t = { title : string; count : string; rows : Page.Row.t list } [@@deriving to_json]

(** Why a first screen could not be drawn: a call that failed (the tool and what it said), or an answer of another shape. *)
type error = Failed of { tool : string; said : string } | Unreadable of string

(** The integrations that have a first screen. *)
val integrations : string list

(** The first screen of [integration], made through [call] (a tool's name and arguments, its answer), when it has one. *)
val screen :
  integration:string -> call:(string -> Yojson.Safe.t -> (Yojson.Safe.t, string) result Lwt.t) -> (t, [> `First of error ]) result Lwt.t option

val explained : error -> string
