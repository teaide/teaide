(** Elm for the answers of an integration's tools: a type alias per object of each answer, a decoder and an encoder
    per answer, and the typed calls that hand a widget a [Feed] of the answer, live ([nameLive], for a tool that only
    reads) or once ([nameOnce]). *)

(** One tool whose answer is typed: the Elm function it is called through (such as [grep]), whether it only reads,
    and its answer's shape. *)
type tool = { call : string; access : Client.access; answer : Schema.t }

(** What the typed answers add to a module: the names it exposes, its declarations up to the typed calls (what a
    model reads), and the decoders and encoders after them, under [coders_heading]. *)
type t = { exposed : Elm_source.Exposing.item list; outline : Elm_source.Declaration.t list; coders : Elm_source.Declaration.t list }

val declared : tool list -> t

(** The comment line a module's decoders and encoders start under; a model reads the module up to it. *)
val coders_heading : string

(** The names a call's answer is reached by: its type, its decoder and its encoder. *)
val type_name : string -> string

val decoder : string -> string
val encoder : string -> string
