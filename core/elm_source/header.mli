(** A module's first line, read through Dartea's lexer and parser alone, the body left unread. *)
type t = private { name : Module_name.t; exposing : Exposing.t } [@@deriving eq, show]

(** Why a source gave no header: none starts it, Dartea refused it, or it names what the tree cannot hold. *)
type error = Headless | Unparsed | Misnamed of string [@@deriving eq, show]

val read : string -> (t, [> `Header of error ]) result

(** The source with its header naming another module, exposing what it did. *)
val renamed : Module_name.t -> string -> (string, [> `Header of error ]) result
