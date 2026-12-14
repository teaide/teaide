(** Reading JSON with what [[@@deriving json]] wrote: no exception leaves here, and no word of the data, which may be a
    secret. *)

type fault = Misshapen | Unknown_case

val read : (Yojson.Basic.t -> 'a) -> Yojson.Safe.t -> ('a, [> `Derived of fault ]) result
