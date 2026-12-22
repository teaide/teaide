(** A checkout's conversations on disk. Every event is appended to [.teaide/chat/journal.jsonl]; a shared
    conversation is also written to [.teaide/threads/<conversation>.jsonl] as a sheet, which git carries. Sheets
    that change on disk (a pull, a merge, a checkout) are read back and their unknown events journaled, and so are the
    events another core on this machine [deliver]ed into [.teaide/chat/inbox/] (a chat moved here), each file once. *)

type t

type error =
  | Unreadable of { path : string; report : string }
  | Unwritable of { path : string; report : string }

(** How publishing a conversation went: written, or which events redaction held back and why. *)
type published = Written | Held of (Ulid.t * Redaction.refusal) list

val conversations : home:string -> int

val open_ : home:string -> (t, [> `Store of error ]) result
val ledger : t -> Ledger.t
val record : t -> Event.t list -> (unit, [> `Store of error ]) result
val import : t -> (int, [> `Store of error ]) result
val deliver : home:string -> Event.t list -> (unit, [> `Store of error ]) result
val publish : t -> secrets:Redaction.secret list -> Ulid.t -> (published, [> `Store of error ]) result
val withdraw : t -> Ulid.t -> (unit, [> `Store of error ]) result
val sheet : t -> Ulid.t -> string
val stamp : t -> Stamp.t
val version : t -> int
val since : t -> int -> Event.t list
val grown : t -> int -> unit Lwt.t
