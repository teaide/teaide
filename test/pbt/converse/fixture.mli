(** A project on disk with its log, and the agents, skills and converse a core runs over it, on the replay model. *)

type t = { dir : string; log : Log.t; hub : Integration.Hub.t; skills : Skills.Catalog.roots; agents : Agents.t; converse : Converse.t }

val session : Protocol.session_id

(** Makes the project and lets [before] write into its chat store first, then starts the agents and converse over it. *)
val make : before:(home:string -> identity:Chat.Home.identity -> 'a) -> t * 'a
