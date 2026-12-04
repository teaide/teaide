(** A sample of change records with its summary and its hash chain head. *)

(** Which writers the pack keeps. *)
type authors = Any_author | Agents_only

(** Which outcomes the pack keeps. *)
type standing = Any_standing | Merged_only

type filters = { authors : authors; standing : standing }

(** What the pack samples: the changes of a period (by when they merged, else when they were staged), or one change. *)
type scope = Period of Period.t | Change of string

(** A record with its links to the journal and the chain over them. *)
type entry = private { record : Record.t; links : Chain.link list; chain : string }

type summary = private { changes : int; independent : int; exceptions : Exception.t list }

type t = private {
  folder : string;  (** The project's folder, whose journal the pack cites. *)
  generated : int;  (** Unix seconds. *)
  scope : scope;
  filters : filters;
  journal : int;  (** The last [seq] of the journal when the pack was made; later events are not read. *)
  entries : entry list;
  summary : summary;
  head : string;
}

val schema : string
val make : folder:string -> generated:float -> scope -> filters -> Journal.t -> t
val to_json : t -> Yojson.Safe.t

(** Why a pack does not verify. *)
type failure =
  | Not_a_pack of string  (** What in the JSON is not a pack of this schema. *)
  | Event_changed of { seq : int; change : string }  (** A cited line is missing from the journal or differs. *)
  | Record_differs of string  (** The change's record is not what its cited events give. *)
  | Record_missing of string  (** The journal puts this change in the sample, and the pack leaves it out. *)
  | Record_extra of string  (** The pack holds a change the journal does not put in the sample. *)
  | Summary_differs
  | Head_differs

(** What a verified pack holds. *)
type verified = private { changes : int; cited : int; head : string }

val verify : Yojson.Safe.t -> Journal.t -> (verified, [> `Verify of failure list ]) result

val folder : Yojson.Safe.t -> string option

val explained : failure -> string
