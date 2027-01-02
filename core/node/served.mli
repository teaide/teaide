(** The [node] integration each core answers: the machine's projects and hosts through its daemon, this project's worktrees with
    their threads, and what the first screens need (recent projects, folders to open, a clone, a new repository, the model a
    project names, goals its repository suggests). *)

(** Where a core runs: the launcher, with no project open, started in some folder; or a project. *)
type room = Launcher of { started_in : string } | Project

(** How one asker gets the person's leave to open a folder. *)
type permission = {
  asker : Protocol.capability_asker;
  left : unit -> unit Lwt.t;  (** When the asker's turn ends, so nobody waits for it. *)
  ask : granted:unit Lwt.t -> string -> Protocol.grant Lwt.t;  (** [granted] comes when the folder was opened from another place. *)
}

val with_project_permission : permission -> (unit -> 'a Lwt.t) -> 'a Lwt.t

(** The name it is hosted by. *)
val integration : string

val host :
  ?allow_projects:(string -> Protocol.grant Lwt.t) ->
  Integration.Hub.t -> project:string -> room:room -> (unit, [> `Hub of Integration.Hub.problem ]) result
