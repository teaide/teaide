(** What a model asks of TeaIDE while it finds a project to open, read from a call of the node integration. *)

(** A project a chat moves into: one TeaIDE lists, by its name, or a folder. *)
type destination = Named of string | Folder of Scope.place

type t =
  | Find of { name : string; under : Scope.place option }
      (** Projects whose folder, or whose git remote, is called [name] (a glob, any case): under [under], or where the scope starts. *)
  | Listing of Scope.place  (** The folders inside one. *)
  | Run of string  (** One command line, run on this computer. *)
  | Open of Scope.place  (** A folder to open as a project in this window. *)
  | Clone of { url : string; into : Scope.place }  (** A repository to clone into a new folder, then open. *)
  | Ask of string  (** A question only the person can answer, in their own words. *)
  | Move of destination  (** The chat of the call goes into this project, and its turn goes on there. *)

(** Why a call is no lookup. *)
type error =
  | Missing of string  (** An argument the tool needs. *)
  | Outside of string  (** A path or repository the scope does not reach. *)
  | Not_a_folder of string
  | Not_a_name of string  (** A project's name with a slash in it. *)
  | Not_a_lookup of string  (** A tool of the node integration that is none of these. *)

(** The call of [tool] with these arguments; [projects] is the folder clones go into. *)
val read : Scope.t -> projects:string -> tool:string -> Yojson.Safe.t -> (t, error) result

(** The folder clones go into: [TEAIDE_PROJECTS], [~/Work] when it is not set. *)
val projects : unit -> string

(** The new folder in [projects] a repository's clone goes into, named after the repository. *)
val clone_folder : projects:string -> string -> string
