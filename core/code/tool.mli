(** [code.search] as a tool of the core's [code] integration: what an agent's program and a widget see of it, and its
    arguments read at the boundary. *)

val tool : Integration.Client.tool

(** What one call asks: the query, the files it is kept to, and how many hits it wants (40 unless it says, at most
    200). *)
type asked = { query : Search.query; glob : Assist.Glob.t option; limit : int }

(** The coded error to answer with when the arguments are not a search. *)
val asked : Yojson.Safe.t -> (asked, Yojson.Safe.t) result
