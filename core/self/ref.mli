(** Something TeaIDE can point at (docs/os.md §7.1): a kind and an id, written as the URI [teaide:<kind>/<id>]. An id
    is any non-empty text; [to_uri] percent-encodes every byte outside the unreserved characters (and outside [/] in
    the path of a file or a layer), and [of_uri] reads that back, so [of_uri (to_uri r) = Ok r]. A ref is parsed once,
    where it comes in. *)

(** What a ref points at. *)
type kind =
  | View  (** A view of the workspace program, by its id. *)
  | Widget  (** One of the person's widgets, by its module. *)
  | Layout  (** A named layout. *)
  | Layer  (** A layer of the workspace program, by its file. *)
  | Pack  (** A workspace pack. *)
  | Session  (** A goal and its chat, written [goal]. *)
  | Agent
  | Person
  | File  (** A file of the project, by its path. *)
  | Diff
  | Comment  (** A comment that starts a thread on a file or a widget. *)
  | Integration
  | Setting
  | Command  (** A command of the workspace program, by its id. *)
  | Evidence  (** The evidence card of a staged change, by the change's id. *)
  | Machine  (** A machine, by its ssh alias; [local] is this one. *)
  | Terminal  (** A terminal session of the [terminal] integration, by its id. *)
  | Thread  (** An Ask thread, by its conversation's id. *)
  | Budget  (** A goal's budget, by the goal's id; [today] is the day's spend. *)
  | Store_app  (** An app a store lists, by its name, written [store]; it opens its page in the IDE Store. *)

type t = private { kind : kind; id : string }

(** Why a text is not a ref. *)
type error = Not_teaide of string | Unknown_kind of string | No_id of string | Bad_escape of string

val kinds : kind list
val word : kind -> string
val kind_of_word : string -> kind option
val make : kind -> string -> t option
val of_uri : string -> (t, [> `Ref of error ]) result
val to_uri : t -> string

(** The URI with the line a file opens at, as [#L<line>] after it; [of_uri] leaves such a part out of the id. *)
val to_uri_at : t -> line:int -> string
