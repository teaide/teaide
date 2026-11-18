(** The collaboration endpoint behind [/collab/]: Yjs documents over the y-websocket protocol at
    [/collab/<doc>?token=…], and the people feed at [/collab/feed?token=…]. Document updates go to
    [.teaide/collab/]; people and comments go to the project log. *)

type t

val create :
  log:Log.t ->
  session:Protocol.session_id ->
  project:Workspace.t ->
  dir:string ->
  owner:Person.Name.t ->
  remote:Origin.t option ->
  t

val own : t -> string -> unit
val origin : t -> local:string -> string -> string option
val person : t -> string -> Person.t option

val serve :
  t ->
  local:string ->
  path:string ->
  query:(string * string) list ->
  headers:(string * string) list ->
  Lwt_io.input_channel ->
  Lwt_io.output_channel ->
  unit Lwt.t
