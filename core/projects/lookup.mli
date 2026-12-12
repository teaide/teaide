(** What a model asks of TeaIDE while it finds a project to open, read from a call of the node integration. *)

(** A project a chat moves into: one TeaIDE lists, by its name, or a folder. *)
type destination = Named of string | Folder of Scope.place

(** Work a chat starts: new work, or more of the chat's last work. *)
type work = New_work | Same_work

(** The branch a new worktree starts from: the project's default branch, or one named; a remote's branch is fetched first. *)
type base = Default_branch | From of Ownership.Branch.t

(** A new worktree's branch: named after the chat, or as given. *)
type branch_name = After_chat | Called of Ownership.Branch.t

(** A new worktree a chat moves into. *)
type worktree = { base : base; name : branch_name }

type t =
  | Find of { name : string; under : Scope.place option }
      (** Projects whose folder, or whose git remote, is called [name] (a glob, any case): under [under], or where the scope starts. *)
  | Listing of Scope.place  (** The folders inside one. *)
  | Run of string  (** One command line, run on this computer. *)
  | Open of Scope.place  (** A folder to open as a project in this window. *)
  | Clone of { url : string; into : Scope.place }  (** A repository to clone into a new folder, then open. *)
  | Ask of string  (** A question only the person can answer, in their own words. *)
  | Move of destination  (** The chat of the call goes into this project, and its turn goes on there. *)
  | Work of work  (** The chat of the call starts work on its request, in a turn of its own. *)
  | Worktree of worktree  (** The chat of the call moves into a new worktree of its project. *)
  | Unworktree of string  (** A worktree of the chat's project to remove, by its folder. *)

(** Why a call is no lookup. *)
type error =
  | Missing of string  (** An argument the tool needs. *)
  | Outside of string  (** A path or repository the scope does not reach. *)
  | Not_a_folder of string
  | Not_a_name of string  (** A project's name with a slash in it. *)
  | Not_a_lookup of string  (** A tool of the node integration that is none of these. *)
  | Not_a_work of string  (** A kind of work that is neither new nor the same. *)
  | Not_a_branch of string  (** A base or a name git does not take as a branch. *)

(** The call of [tool] with these arguments; [projects] is the folder clones go into. *)
val read : Scope.t -> projects:string -> tool:string -> Yojson.Safe.t -> (t, error) result

val projects : unit -> string

val clone_folder : projects:string -> string -> string
