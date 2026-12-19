(** Where a widget the project's journal knows stands for one config folder (D99). The journal is the project's, but
    a personal widget's file lives in the config folder that made it: an entry another config folder made, or whose
    file is gone, never shows as running. An entry that names another config folder is elsewhere; an old entry with no
    config is this folder's only when the core hosts it, gone when its file was the project's, and elsewhere otherwise. *)

(** Where the journal last put a widget's file: the config folder the event named ([None] for the project's own
    widgets and for entries older than config identities), its path when the event said it, its source when the
    journal kept it, and the config folders that took it out of their list since it was last made. *)
type place = { config : string option; path : string option; source : string option; dropped : string list }

(** Whether this core hosts a widget of that name now. *)
type hosting = Hosted_here | Not_hosted

(** Whether a file is at a path. *)
type presence = Present | Absent

(** Whether its source can come back into this config folder: kept in the journal, or still in the other folder. *)
type recovery = Recoverable | Unrecoverable

val recovery_to_json : recovery -> Yojson.Basic.t

(** The config folder a core runs with, its project, and whether a file is at a path. *)
type here = { config : Config_folder.t; project : string; present : string -> presence }

type t =
  | Here  (** This config folder's or the project's, and the core hosts it. *)
  | Gone of { path : string; recovery : recovery }  (** This config folder's or the project's, and its file is no longer there. *)
  | Elsewhere of { path : string; recovery : recovery }  (** Made in another config folder. *)
  | Dropped  (** This config folder took it out of its list. *)

val of_place : here -> name:string -> hosting -> place -> t
