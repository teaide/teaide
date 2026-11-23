(** One immutable event of a native work object (an issue or a board), with an id no other machine mints. An object
    is the set of its events: links and comments only grow, and each field is a register the latest writer holds, as
    Ask threads work ([Chat.Event]). *)

(** What a native object is. *)
type kind = Issue | Board

(** How far an issue has come, as Jira's status categories order a board. *)
type category = To_do | In_progress | Done

(** A workflow status: its name and its category. *)
type status = { name : string; category : category }

(** Where an imported object came from. *)
type source = Jira | Notion

(** The object an import came from: its tool, its key there (DREAM-12), and its address. *)
type origin = { source : source; key : string; url : string }

(** How one object relates to another, read from the side that holds the link. *)
type relation = Blocks | Relates | Duplicates | Clones | Child_of | Named of string  (** A link type of the tool's own. *)

(** Whether the object holding a link is its outward side (it blocks) or its inward side (it is blocked by). *)
type direction = Outward | Inward

(** Where a link points: an object of this workspace, or one of a tool it was not imported from. *)
type target = Native of Chat.Ulid.t | Foreign of origin

(** A register: a later write replaces it. A board's card is one register per issue, [None] taking it off the board. *)
type field =
  | Title of string
  | Body of string
  | Status of status
  | Assignee of string option
  | Labels of string list
  | Columns of string list
  | Card of { issue : Chat.Ulid.t; column : string option }

type change =
  | Created of kind  (** The earliest counts. *)
  | Set of field
  | Linked of { relation : relation; direction : direction; target : target }
  | Commented of string
  | Imported of origin  (** The earliest counts. *)

type t = { id : Chat.Ulid.t; subject : Chat.Ulid.t; stamp : Chat.Stamp.t; author : Chat.Author.t; change : change }

type refusal =
  | Not_object
  | Missing of string  (** A field that is absent or of another type. *)
  | Bad_id of { field : string; refusal : Chat.Ulid.refusal }
  | Bad_author of Chat.Author.refusal
  | Unknown_tag of { field : string; tag : string }

val register : field -> string
val category_of_string : string -> category
val category_to_string : category -> string
val source_to_string : source -> string
val compare : t -> t -> int
val to_json : t -> Yojson.Safe.t
val of_json : Yojson.Safe.t -> (t, [> `Event of refusal ]) result
