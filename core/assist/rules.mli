(** Project rules for agents: [AGENTS.md] at the root, nested [AGENTS.md] files for the folders they sit in, and
    [.teaide/rules/*.md] scoped by their front matter ([alwaysApply], [globs], [description]). *)

(** Which work a rule is for. *)
type scope =
  | Always  (** Every session: the root [AGENTS.md], or a rule file that says so or says nothing. *)
  | Within of string  (** Files under this folder: a nested [AGENTS.md]. *)
  | Globs of Glob.t * Glob.t list  (** Files a pattern matches. *)
  | On_request of string  (** Only listed by this description; the agent reads it when it needs it. *)

type t = private { path : string; scope : scope; body : string }

(** Why a rule applies to a session. *)
type reason =
  | Always_applies
  | Inside of { touched : string; directory : string }
  | Touches of { touched : string; glob : Glob.t }
  | Listed

(** A rule given to a session: why, how much of its body fit under the cap, and that part. *)
type applied = private { rule : t; reason : reason; fit : Protocol.fit; text : string }

val cap : int
val read : path:string -> string -> t
val found : project:string -> touching:string list -> t list
val everywhere : project:string -> t list
val applying : cap:int -> touching:string list -> t list -> applied list
val prompt : applied list -> string
val described : t -> Protocol.rule_scope
val to_protocol : applied -> Protocol.rule_applied
