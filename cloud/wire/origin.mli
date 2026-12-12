(** An HTTP origin, [http://host:port]: the cloud server's, or the loopback address a core serves on. v0 speaks plain HTTP. *)

type t = private { host : string; port : int }

val of_string : string -> t option
val to_string : t -> string
val to_json : t -> Yojson.Safe.t
val of_json : string -> Yojson.Safe.t -> (t, [> `Cloud_wire of Decode.error ]) result
