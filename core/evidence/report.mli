(** The pack as one self-contained HTML page, printable on A4. *)

val html : Pack.t -> string

val embedded : string -> Yojson.Safe.t option
