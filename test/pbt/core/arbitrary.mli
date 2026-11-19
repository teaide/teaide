(** Messages of the protocol built from its schema. *)

val message : Schema.message list -> (string * Yojson.Safe.t) QCheck2.Gen.t
val body : Protocol.body QCheck2.Gen.t
