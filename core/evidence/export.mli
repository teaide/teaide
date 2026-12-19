(** Writing evidence packs out: one file in a format, or both formats beside the project's journal. *)

(** A pack's format, as [--format] names it. *)
type format = Json | Html

val format_of_json : Yojson.Basic.t -> format
val format_to_json : format -> Yojson.Basic.t
val all_of_format : format list

(** Why nothing was written. *)
type error =
  | Unreadable of Journal.error
  | Unwritable of { path : string; report : string }
  | Unordered of Period.error  (** The asked period ends before it starts. *)
  | Not_a_day of string  (** A bound of the asked period is not written YYYY-MM-DD. *)

(** The files written and the pack in them. *)
type written = { json : string; html : string; pack : Pack.t }

val text : format -> Pack.t -> string
val pack : project:string -> now:float -> Pack.scope -> Pack.filters -> (Pack.t, [> `Export of error ]) result
val file : string -> string -> (unit, [> `Export of error ]) result

val beside : project:string -> now:float -> Pack.scope -> Pack.filters -> (written, [> `Export of error ]) result

val scope : now:float -> Protocol.evidence_scope -> (Pack.scope, [> `Export of error ]) result
val explained : error -> string
