(** The tools of the core's [code] integration, [code.search] and [code.symbol]: what an agent's program and a widget
    see of them, and their arguments read at the boundary. *)

(** What one search asks: the query, the files it is kept to, and how many hits it wants (40 unless it says, at most
    200). *)
type asked = { query : Search.query; glob : Assist.Glob.t option; limit : int }

(** The coded error to answer with when the arguments are not a search. *)
val asked : Yojson.Safe.t -> (asked, Yojson.Safe.t) result

(** What one symbol query asks: the name, and how many definitions it wants (20 unless it says, at most 100). *)
type named = { name : string; most : int }

(** The coded error to answer with when the arguments name nothing. *)
val named : Yojson.Safe.t -> (named, Yojson.Safe.t) result

(** The answer to a symbol query from the definitions found ([Index.definitions]): at most as many as asked, each with
    how often the folder's files use its name, and how many more. *)
val defined : Engine.t -> root:string -> Index.definition list -> named -> Yojson.Safe.t

val search : (asked -> Search.t Lwt.t) -> Integration.Hub.served
val symbol : (named -> Yojson.Safe.t Lwt.t) -> Integration.Hub.served
