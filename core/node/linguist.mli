(** How other programs name their files: the programming language of a file, read from its extension, and a folder's README. *)

type t =
  | Ocaml
  | Reason
  | Elm
  | Javascript
  | Typescript
  | Python
  | Go
  | Rust
  | C
  | Cpp
  | Csharp
  | Java
  | Kotlin
  | Swift
  | Ruby
  | Php
  | Haskell
  | Scala
  | Elixir
  | Erlang
  | Clojure
  | Lua
  | Dart
  | Zig
  | Nix
  | Shell
  | Sql
  | Html
  | Css

val to_json : t -> Yojson.Basic.t

val of_path : string -> t option

val readme : string list -> string option
