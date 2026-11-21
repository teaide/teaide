(** Strict reading of the URL-safe base64 that Web Push writes keys in: canonical, trailing padding tolerated. *)

val decode : string -> string option
