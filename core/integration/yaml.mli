(** The YAML that API descriptions are written in, read as JSON: block and flow collections,
    plain, quoted and block scalars, anchors and aliases. *)

type error =
  | Unclosed of int  (** A quoted scalar or flow collection starting on this line never closes. *)
  | Unexpected of int  (** This line does not fit where it stands. *)
  | Unknown_alias of string  (** An alias names no anchor before it. *)

val parse : string -> (Yojson.Safe.t, [> `Yaml of error ]) result
val error_to_json : error -> Yojson.Basic.t
