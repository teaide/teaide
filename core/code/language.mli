(** The languages whose files the repository map outlines, read from a file's extension. *)

type t = Ocaml | Ocaml_interface | Javascript | Typescript | Elm | Python | Go | Rust

val of_path : string -> t option
