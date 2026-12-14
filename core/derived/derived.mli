(** Reading JSON with what [[@@deriving json]] wrote: no exception leaves here, and no word of the data, which may be a
    secret. *)

type fault = Misshapen | Unknown_case

val read : (Yojson.Basic.t -> 'a) -> Yojson.Safe.t -> ('a, [> `Derived of fault ]) result

(** What a tool takes, from one type: the schema a model sees, and the reader of what it sends. *)
type 'a arguments = { schema : Yojson.Basic.t; of_json : Yojson.Basic.t -> 'a }

(** A tool that takes no arguments. *)
val nothing : unit arguments

val given : 'a arguments -> Yojson.Safe.t -> ('a, [> `Arguments of string ]) result
(** The arguments a model sent, or what is wrong in them; the words quote what it sent, so they go back to it only. *)
