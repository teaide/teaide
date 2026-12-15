(** Reading JSON with what [[@@deriving json]] wrote: no exception leaves here, and no word of the data, which may be a
    secret. *)

type fault = Misshapen | Unknown_case

val read : (Yojson.Basic.t -> 'a) -> Yojson.Safe.t -> ('a, [> `Derived of fault ]) result

(** The same of a text, which may be no JSON at all. *)
val parsed : (Yojson.Basic.t -> 'a) -> string -> ('a, [> `Derived of fault ]) result

(** Words a tool cannot do without: a blank text is refused as it is read. *)
module Words : sig
  type t = private string

  val of_string : string -> t option

  (** The words without the space around them. *)
  val said : t -> string

  (** The same of an optional text, where a blank one says nothing. *)
  val spoken : string option -> string option

  val of_json : Yojson.Basic.t -> t
  val to_json : t -> Yojson.Basic.t
  val t_jsonschema : Yojson.Basic.t
end

(** JSON another program made, such as a page's script, passed on as it came. *)
module Foreign : sig
  type t = Foreign of Yojson.Basic.t

  val taken : Yojson.Safe.t -> t
  val given : t -> Yojson.Safe.t

  (** What it is, where its type is known after all. *)
  val read : (Yojson.Basic.t -> 'a) -> t -> ('a, [> `Derived of fault ]) result

  val of_json : Yojson.Basic.t -> t
  val to_json : t -> Yojson.Basic.t
  val t_jsonschema : Yojson.Basic.t
end

(** An object whose keys are data, such as names, in the order they were written. *)
module Keyed : sig
  type 'a t = Keyed of (string * 'a) list

  val of_json : (Yojson.Basic.t -> 'a) -> Yojson.Basic.t -> 'a t
  val to_json : ('a -> Yojson.Basic.t) -> 'a t -> Yojson.Basic.t
  val t_jsonschema : Yojson.Basic.t -> Yojson.Basic.t
end

(** Opened after [Jsonkit.Primitives], it makes the derived readers of a file a person edits, or of another program's
    output, take what fits: an optional field that does not fit reads as none, an element of a list is left out. *)
module Lenient : sig
  val option_of_json : (Yojson.Basic.t -> 'a) -> Yojson.Basic.t -> 'a option
  val list_of_json : (Yojson.Basic.t -> 'a) -> Yojson.Basic.t -> 'a list
end

(** Our fields put into an object of the person's: each in its place, or last where it was not; a field of [own] that ours
    leaves out is taken away, and every other one of theirs stays as it was. *)
val merged : own:string list -> Yojson.Basic.t -> Yojson.Safe.t -> Yojson.Safe.t

(** A word of a closed set that a program lists itself, such as the kinds of a protocol's variant: the schema lists the words,
    and any other is refused as it is read. *)
module One_of (Set : sig
  type t

  val all : t list
  val to_string : t -> string
end) : sig
  type t = One of Set.t

  val of_json : Yojson.Basic.t -> t
  val to_json : t -> Yojson.Basic.t
  val t_jsonschema : Yojson.Basic.t
end

(** An object with no fields, such as the arguments of a tool that takes none. *)
val no_fields : Yojson.Safe.t

(** What a tool takes, from one type: the schema a model sees, and the reader of what it sends. *)
type 'a arguments = { schema : Yojson.Basic.t; of_json : Yojson.Basic.t -> 'a }

(** A tool that takes no arguments. *)
val nothing : unit arguments

val given : 'a arguments -> Yojson.Safe.t -> ('a, [> `Arguments of string ]) result
(** The arguments a model sent, or what is wrong in them; the words quote what it sent, so they go back to it only. *)

val declared : Yojson.Basic.t -> Yojson.Safe.t
(** A derived schema with the fields of each object in the order their type declares them: jsonkit writes them last first. *)
