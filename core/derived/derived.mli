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

(** Structural transformations of objects whose fields are already encoded. *)
module Object : sig
  val fields : [> `Assoc of (string * 'a) list ] -> (string * 'a) list option
  val map : (string * 'a -> string * 'a) -> ([> `Assoc of (string * 'a) list ] as 'b) -> 'b
  val first : (Yojson.Basic.t -> 'a) -> Yojson.Basic.t -> 'a
  val join : Yojson.Basic.t -> Yojson.Basic.t -> Yojson.Basic.t
end

val string_schema : format:string -> Yojson.Basic.t

(** JSON another program made, such as a page's script, passed on as it came. *)
module Foreign : sig
  type t = Foreign of Yojson.Basic.t

  val taken : Yojson.Safe.t -> t
  val given : t -> Yojson.Safe.t

  (** What a reader makes of it, as [read] answers. *)
  val read : (Yojson.Basic.t -> 'a) -> t -> ('a, [> `Derived of fault ]) result

  val of_json : Yojson.Basic.t -> t
  val to_json : t -> Yojson.Basic.t
  val t_jsonschema : Yojson.Basic.t
end

(** A whole number a model sends, which may come as text. *)
module Number : sig
  type t = Number of int

  val value : default:int -> t option -> int
  val of_json : Yojson.Basic.t -> t
  val to_json : t -> Yojson.Basic.t
  val t_jsonschema : Yojson.Basic.t
end

(** A yes or no a model sends, which may come as text. *)
module Flag : sig
  type t = On | Off

  (** What is meant when it is on, and when it is off or not given. *)
  val fold : on:'a -> off:'a -> t option -> 'a

  val of_json : Yojson.Basic.t -> t
  val to_json : t -> Yojson.Basic.t
  val t_jsonschema : Yojson.Basic.t
end

(** Several texts a model sends, such as paths: as one text with one a line, or as a JSON array. *)
module Lines : sig
  type t = Lines of string list

  val of_json : Yojson.Basic.t -> t
  val to_json : t -> Yojson.Basic.t
  val t_jsonschema : Yojson.Basic.t
end

(** The names of an object whose keys are not ours, such as the scripts of a package.json. *)
module Keys : sig
  type t = Keys of string list

  val of_json : Yojson.Basic.t -> t
end

(** An object with no keys, which some protocols want where there is nothing to say. *)
module Empty : sig
  type t = Empty

  val to_json : t -> Yojson.Basic.t
end

(** A list another program sends, of which an element the reader refuses is left out and the others kept. *)
module Sifted : sig
  type 'a t = Sifted of 'a list

  val of_json : (Yojson.Basic.t -> 'a) -> Yojson.Basic.t -> 'a t
  val to_json : ('a -> Yojson.Basic.t) -> 'a t -> Yojson.Basic.t
end

(** Several texts a model sends as a JSON array, or one alone. *)
module Texts : sig
  type t = Texts of string list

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

(** A word of a closed set read and written by its variant's derived codec, [[@name]] giving each constructor's word and
    [[@@compact_variants]] writing it bare. *)
module Word : sig
  val read : (Yojson.Basic.t -> 'a) -> string -> 'a option
  val said : ('a -> Yojson.Basic.t) -> 'a -> string
end

(** An object with no fields, such as the arguments of a tool that takes none. *)
val no_fields : Yojson.Safe.t

(** What a tool takes, from one type: the schema a model sees, and the reader of what it sends. *)
type 'a arguments = { schema : Yojson.Basic.t; of_json : Yojson.Basic.t -> 'a }

(** A tool that takes no arguments. *)
val alternatives : Yojson.Basic.t list -> Yojson.Basic.t

val nothing : unit arguments

val given : 'a arguments -> Yojson.Safe.t -> ('a, [> `Arguments of string ]) result
(** The arguments a model sent, or what is wrong in them; the words quote what it sent, so they go back to it only. *)

val missing : 'a arguments -> Yojson.Safe.t -> string option
(** The first field the type cannot do without that the JSON lacks. *)

val declared : Yojson.Basic.t -> Yojson.Safe.t
(** A derived schema with the fields of each object in the order their type declares them: jsonkit writes them last first. *)
