(** What one model turn may still call. A hosted program's turn makes at most [cap] calls and [searches] catalog
    searches, never a call it made already while nothing changed since, and a second refused call ends it. A chat's own
    session only counts its calls. *)

(** A call as the budget counts it. *)
type call =
  | Search of string  (** A catalog search, by its words. *)
  | Reads of string  (** A call that changes nothing, by its tool and arguments. *)
  | Changes  (** A call that may change something: what was read before may read differently after. *)

(** A call made already: still running, or answered. *)
type 'answer earlier = Running | Answered of 'answer

(** What a call gets. *)
type 'answer verdict =
  | Run
  | Repeated of 'answer earlier  (** The same call ran already, with nothing changed since. *)
  | Searches_spent  (** The turn searched the catalog [searches] times. *)
  | Spent  (** The turn made [cap] calls, or a refused call twice: it ends. *)

(** Whether the turn may still call. *)
type standing = Going | Ended

(** Whose turn it holds. *)
type pace =
  | Program  (** A hosted program's: the limits above, and its turn ends at them. *)
  | Session  (** A chat's own Claude Code or Codex, whose code may not have printed what a call answered: every call runs. *)

type 'answer t

val cap : int
val searches : int

(** The calls a session's turn makes before TeaIDE asks the person whether it goes on. *)
val session_calls : int
val start : pace -> 'answer t
val asked : 'answer t -> call -> 'answer t * 'answer verdict
val answered : 'answer t -> call -> 'answer -> 'answer t
val standing : 'answer t -> standing

(** The calls the turn made. *)
val made : 'answer t -> int
