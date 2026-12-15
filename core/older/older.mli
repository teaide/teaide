(** What was written to disk before 2026-12-14, when a variant was [{"tag": "cover", "seconds": 20}]: turned once into
    jsonkit's compact form, [["cover", {"seconds": 20}]], by following the type the value has. *)

(** The core's own files, named as the protocol's types are. *)

val chat_event : Schema.ty
val work_event : Schema.ty
val access_event : Schema.ty
val place : Schema.ty
val stack : Schema.ty
val arrangements : Schema.ty
val listing : Schema.ty
val model_settings : Schema.ty

(** A value in today's form; one already in it comes back as it is. A protocol's event is read as its kind says. *)
val value : Schema.ty -> Yojson.Safe.t -> Yojson.Safe.t

val event : Yojson.Safe.t -> Yojson.Safe.t

(** An object whose keys are data, each of its values in today's form. *)
val each : Schema.ty -> Yojson.Safe.t -> Yojson.Safe.t

(** A value of today as it was written before, for ids that were made from that text. *)
val before : Schema.ty -> Yojson.Safe.t -> Yojson.Safe.t

val event_before : Yojson.Safe.t -> Yojson.Safe.t

(** How a value was found on disk: in today's form, or in the one before, with its JSON in today's. *)
type 'a found = Current of 'a | Converted of { value : 'a; json : Yojson.Safe.t }

(** What today's reader takes, at once or after [convert]; its first refusal when it takes neither. *)
val read : (Yojson.Safe.t -> ('a, 'e) result) -> convert:(Yojson.Safe.t -> Yojson.Safe.t) -> Yojson.Safe.t -> ('a found, 'e) result

val found : 'a found -> 'a

(** The same of JSON that is read further on, in parts. *)
val seen : convert:(Yojson.Safe.t -> Yojson.Safe.t) -> Yojson.Safe.t -> Yojson.Safe.t found

(** Puts the text in the place of the file at once and leaves the old file beside it as [NAME.before-variants], once.
    Nothing happens to a file that changed since [was] was read from it. *)
val replace : path:string -> was:string -> string -> (unit, [> `Older of string ]) result

(** The text of a journal with each line of before in today's form: a line [reader] refuses, and takes once converted. A
    text with no such line is none; any other line stays as it is. *)
val lines : (Yojson.Safe.t -> ('a, 'e) result) -> convert:(Yojson.Safe.t -> Yojson.Safe.t) -> string -> string option

(** The same text as it is to be read, its file replaced when a line was converted. A file that cannot be written stays,
    and is converted again the next time. *)
val journal : path:string -> (Yojson.Safe.t -> ('a, 'e) result) -> convert:(Yojson.Safe.t -> Yojson.Safe.t) -> string -> string

(** The value of a file that is one JSON value, the file replaced when it was converted. *)
val document : printed:[ `On_a_line | `Indented ] -> path:string -> was:string -> 'a found -> 'a
