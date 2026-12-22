(** Messages of the protocol built from its schema. *)

val value : Schema.ty -> Yojson.Safe.t QCheck2.Gen.t
val message : Schema.message list -> (string * Yojson.Safe.t) QCheck2.Gen.t
val payload : ids:(string -> string QCheck2.Gen.t) -> Schema.message -> Yojson.Safe.t QCheck2.Gen.t
val every : ids:(string -> string QCheck2.Gen.t) -> Schema.message list -> (string * Yojson.Safe.t) list QCheck2.Gen.t
val body : Protocol.body QCheck2.Gen.t

(** A value of this type, given in today's form, as it was written before: a variant as an object with its case in [tag]. *)
val tagged : Schema.ty -> Yojson.Safe.t -> Yojson.Safe.t
