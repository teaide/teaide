(** The layout store (docs/os.md §3.5): every person's arrangements of the workspace packs. Commits are logged as
    [arrangement.committed {person, device, form, layout, changes}], so an arrangement is a fold of the log; the store
    keeps that fold as a snapshot file ([.teaide/layout/arrangements.json]) and folds only the log's tail after it when
    the core starts. Sheets follow a person on every device of one form; documents stay on one device. *)

type t

(** Who looks: a person, on one device, of one form. *)
type viewer = { person : Protocol.person_id; device : string; form : Protocol.device_form }

(** Why the snapshot was not written. *)
type error = Unwritable of { path : string; report : string }

(** [owner] receives the commits of logs written before arrangements were keyed by person ([layout.committed]). *)
val open_ : Log.t -> session:Protocol.session_id -> owner:Protocol.person_id -> dir:string -> t

(** Logs one gesture's changes for the layout and applies them; [by] is passed on to [changed] untouched. *)
val commit : t -> viewer -> by:int -> layout:string -> Protocol.layout_change list -> unit

(** The viewer's arrangement as the reply the shell reads. *)
val arrangement : t -> viewer -> Protocol.reply

(** Resolves at the next commit, with the person who committed and the [by] it gave. *)
val changed : t -> (Protocol.person_id * int) Lwt.t

(** Writes the snapshot now (the store also does after every 64 commits and after folding a tail at start). *)
val compact : t -> (unit, [> `Store of error ]) result

(** The [layout] integration for agents and widgets: [arrangement] reads the owner's, [commit] changes it (asking the
    consent card). *)
val host : t -> owner:Protocol.person_id -> Integration.Hub.t -> (unit, [> `Hub of Integration.Hub.problem ]) result
