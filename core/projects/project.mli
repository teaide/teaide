(** A project on this machine: a git repository (all its worktrees one project), a plain folder, or General. *)

type t = private
  | Repository of { common : string; main : string option; name : string }
      (** [common] is git's common directory, the project's identity; [main] the main folder, none for a bare one. *)
  | Folder of { path : string; name : string }
  | General of { path : string }

val of_folder : general:string -> string -> (t, [> `Project of string ]) result
val key : t -> string
val name : t -> string
val folder : t -> string
val checkouts : t -> (Checkout.t list, [> `Checkout of Checkout.error | `Git of string ]) result Lwt.t
val kind : t -> Protocol.project_kind

(** A folder the person gave TeaIDE: inside a known one, approved in this core session, or a checkout of a known project. *)
val permitted : general:string -> known:string list -> Scope.place -> Scope.place option
