(** The layout store (docs/os.md §3.5): every person's arrangements of the workspace packs. A gesture's changes are
    logged as one [arrangement.committed {person, device, form, layout, changes}], so an arrangement is a fold of the
    log; the store keeps that fold as a snapshot ([.teaide/layout/arrangements.json], written after every 64 commits
    and after folding a tail at start) and folds only the log's tail after it when the core starts. Sheets follow a
    person on every device of one form; documents stay on one device. Commits of older logs ([layout.committed],
    keyed by a browser's viewer id) fold as the owner's on a desktop. [changed] resolves once a commit after the
    stamp [since] is in, with the newest stamp and each commit's person and the [by] its committer gave, so a socket
    can tell its own commits from another device's and misses none that land while it answers an earlier one. The [layout]
    integration lets agents and widgets read and change the owner's arrangement, through the consent card. *)

type t

(** Who looks: a person, on one device, of one form. *)
type viewer = { person : Protocol.person_id; device : string; form : Protocol.device_form }

(** Why the snapshot was not written. *)
type error = Unwritable of { path : string; report : string }

val open_ : Log.t -> session:Protocol.session_id -> owner:Protocol.person_id -> dir:string -> t
val commit : t -> viewer -> by:int -> layout:string -> Protocol.layout_change list -> unit
val arrangement : t -> viewer -> Protocol.reply
val sheets : t -> viewer -> Arrangement.sheets
val stamp : t -> int
val changed : t -> since:int -> (int * (Protocol.person_id * int) list) Lwt.t
val compact : t -> (unit, [> `Store of error ]) result
val host : t -> owner:Protocol.person_id -> Integration.Hub.t -> (unit, [> `Hub of Integration.Hub.problem ]) result
