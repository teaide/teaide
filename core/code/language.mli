(** The languages whose files the repository map outlines, read from a file's extension. *)

type t = Ocaml | Ocaml_interface | Javascript | Typescript | Elm | Python | Go | Rust

val of_path : string -> t option

(** The language the [lsp] integration names the server of the language's files by, when it has one. *)
val server : t -> string option
