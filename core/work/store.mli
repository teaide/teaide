(** The organization's native objects on disk: one sheet per object, [<folder>/<id>.jsonl], so a clone of the workspace
    merges concurrent edits with a union merge ([.gitattributes] says so). The store reads every sheet when it opens and
    whichever changed size or time since it last looked when asked to [refresh]. *)

type t

type error = Unwritable of { path : string; report : string }

val open_ : folder:string -> t
val ledger : t -> Ledger.t
val refresh : t -> Event.t list
val record : t -> Event.t list -> (unit, [> `Store of error ]) result
val stamp : t -> Chat.Stamp.t
