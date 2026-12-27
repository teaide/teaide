(** A chat's checkout as the editor beside the chat reads it (docs/home.md, H4): its files as git sees them ([Code.Files])
    with the files the chat's agents added, a file read only inside the checkout ([Workspace.Path]), and the chat's
    changes the person has not discarded, which a search reads in place of the files on disk. *)

type t

(** Why a chat's checkout is not read: its folder is not there any more. *)
type error = Gone of string

val opened : string -> Protocol.chat_change list -> (t, [> `Chat_files of error ]) result
val root : t -> string

(** Every file with its folders, a folder right before what it holds, in path order: at most 20 000 files, and how
    many more. *)
val tree : t -> Protocol.chat_tree

(** A file's text, its path parsed inside the checkout: never absolute, through [..], or out by a link. *)
val read : t -> string -> (Protocol.chat_file, Protocol.problem) result

(** What the checkout holds that no commit does, beside the chat's own changes: each file as in the last commit and as it is
    now. A file the chat's changes tell whole is left out; one too large or not text has neither text. *)
val uncommitted : t -> Protocol.chat_change list Lwt.t

(** What one commit holds that another does not, each file whole on both sides, and how many more files changed. *)
val between : string -> from:string -> until:string -> (Protocol.chat_change list * int) Lwt.t

val staged : t -> Code.Search.staged list
