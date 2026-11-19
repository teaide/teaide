(** Shared knobs of the property tests: [PBT_COUNT] multiplies every count, [PBT_SEED] fixes the seed. *)

val count : int -> int
val run : QCheck2.Test.t list -> unit
val utf8 : string QCheck2.Gen.t
val key : string QCheck2.Gen.t
val json : Yojson.Safe.t QCheck2.Gen.t
