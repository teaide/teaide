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

(** Whose idea it is to have two models think a task through. *)
type call_for = Person | Agent

(** A task for two models to think through, and the second one as the person named it. *)
type groom = { called_for : call_for; partner : string option }

(** A step of the plan an agent shows for its turn, by where it stands, and what it does. *)
type step = Todo of Derived.Words.t | Doing of Derived.Words.t | Done of Derived.Words.t

(** A comment on a line of the chat's pull request. *)
type comment = { path : string; line : Protocol.pull_line; text : string }

(** An agent's part in a review: its answer, its words on the whole and its comments, none of them sent. *)
type suggestion = { answer : Protocol.review_answer; words : string; comments : comment list }

(** A helper an agent starts: what the person sees it called, its whole task, and the model as the person named it, or the chat's own. *)
type helper = { called : string; task : string; on : string option }

type t =
  | Find of { name : string; under : Scope.place option }
      (** Projects whose folder, or whose git remote, is called [name] (a glob, any case): under [under], or where the scope starts. *)
  | Listing of Scope.place  (** The folders inside one. *)
  | Preview of Scope.place  (** One folder in detail: git, languages, size, chats, README. *)
  | Changes of Scope.place  (** The changed files of each repository inside a folder. *)
  | Run of string  (** One command line, run on this computer. *)
  | Open of Scope.place  (** A folder to open as a project in this window. *)
  | Clone of { url : string; into : Scope.place }  (** A repository to clone into a new folder, then open. *)
  | Ask of string  (** A question only the person can answer, in their own words. *)
  | Move of destination  (** The chat of the call goes into this project, and its turn goes on there. *)
  | Work of work  (** The chat of the call starts work on its request, in a turn of its own. *)
  | Worktree of worktree  (** The chat of the call moves into a new worktree of its project. *)
  | Unworktree of string  (** A worktree of the chat's project to remove, by its folder. *)
  | Groom of groom  (** The chat's task, for two models to think through before any work. *)
  | Plan of step list  (** The plan of the turn that calls, for the person to see. *)
  | Show  (** The diff of the chat that calls, for the person to open. *)
  | Pull of Pull_link.t  (** A pull request to open in a worktree of its own, for the chat that calls to review. *)
  | Suggest of suggestion  (** What the agent would write in the chat's review of its pull request. *)
  | Switch of Derived.Words.t  (** The model the chat that calls goes on with, as the person named it. *)
  | Help of helper * helper list  (** Helpers to run at the same time for the turn that calls. *)

(** What a call names that cannot be looked up. *)
type unfit =
  | Outside of string  (** A path or repository the scope does not reach. *)
  | Not_a_folder of string
  | Not_a_name of string  (** A project's name with a slash in it. *)
  | Not_a_branch of string  (** A base or a name git does not take as a branch. *)
  | Not_a_pull of string  (** Neither a pull request's link nor its number. *)
  | No_helper  (** A call for helpers that names none. *)
  | Crowd of { most : int }  (** More helpers in one call than run at once. *)

(** Why a call is no lookup. *)
type error =
  | Not_a_lookup of string  (** A tool of the node integration that is none of these. *)
  | Malformed of string  (** What is wrong in the arguments, in words for who sent them. *)
  | Unfit of unfit

(** The arguments of one of these tools as they came, before the scope says what they reach. *)
type asked
type reach = Discovery | Scoped
val reach : asked -> reach

(** What a call opens of the person's files, for the hub's gate. *)
val touches : asked -> Integration.Touch.t

(** The tools of the node integration that ask for a lookup. *)
val offers : asked Integration.Offer.t list

(** The one that has a second model think along; a chat's own turn answers it. *)
val groom_tool : string

(** The one that shows the plan of a chat's turn; the turn itself answers it. *)
val plan_tool : string
val diff_tool : string

(** The ones a chat reviews a pull request with; its own turn answers them. *)
val pull_tool : string
val review_tool : string
val model_tool : string

(** The one that starts helpers for a chat's turn; the turn itself answers it. *)
val helpers_tool : string

(** The tools about a chat itself, which its turn has and a helper does not. *)
val of_the_chat : string list

(** What [node.open] takes: a folder, and the machine it is on. *)
type placing = { folder : Derived.Words.t; host : string option }

val placing : placing Derived.arguments
val resolved : Scope.t -> projects:string -> asked -> (t, unfit) result

(** The call of [tool] with these arguments; [projects] is the folder clones go into. *)
val read : Scope.t -> projects:string -> tool:string -> Yojson.Safe.t -> (t, error) result

val projects : unit -> string

val clone_folder : projects:string -> string -> string
