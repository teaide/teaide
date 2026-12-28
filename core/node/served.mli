(** The [node] integration each core answers: the machine's projects and hosts through its daemon, this project's worktrees with
    their threads, and what the first screens need (recent projects, folders to open, a clone, a new repository, the model a
    project names, goals its repository suggests). *)

(** Where a core runs: the launcher, with no project open, started in some folder; or a project. *)
type room = Launcher of { started_in : string } | Project

val with_project_permission : (string -> Protocol.grant Lwt.t) -> (unit -> 'a Lwt.t) -> 'a Lwt.t

(** The name it is hosted by. *)
val integration : string

val host :
  ?allow_projects:(string -> Protocol.grant Lwt.t) ->
  Integration.Hub.t -> project:string -> room:room -> (unit, [> `Hub of Integration.Hub.problem ]) result
