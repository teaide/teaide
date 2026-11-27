(** Goals the repository itself suggests: from what it says needs doing, never anything it does not contain. *)

(** A marker comment's word. *)
type marker = Fixme | Todo | Hack | Xxx

(** What the repository says needs doing, as it was found. *)
type fact =
  | Marker of { marker : marker; path : string; line : int; text : string }  (** A comment such as [TODO Move this check]. *)
  | Failing of { test : string; path : string option; message : string }  (** A test that failed in the latest run. *)
  | Issue of { number : int; title : string }  (** An open issue of the project's repository. *)

(** A goal to give the agents, and the fact it comes from. *)
type t = private { goal : string; fact : fact }

(** At most three suggestions: failing tests first, then open issues, then markers (FIXME before TODO, one per file), each fact
    used once. Equal sets of facts give equal suggestions in the same order. *)
val derive : fact list -> t list

(** A [git grep -n] line ([path:line:content]) as a marker, when it holds one with something to say after the word. *)
val marker_of_grep : string -> fact option

val to_json : t -> Yojson.Safe.t
