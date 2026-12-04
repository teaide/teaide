type t = Ocaml | Ocaml_interface | Javascript | Typescript | Elm | Python | Go | Rust

let of_path path =
  match String.lowercase_ascii (Filename.extension path) with
  | ".ml" -> Some Ocaml
  | ".mli" -> Some Ocaml_interface
  | ".js" | ".jsx" | ".mjs" | ".cjs" -> Some Javascript
  | ".ts" | ".tsx" | ".mts" | ".cts" -> Some Typescript
  | ".elm" -> Some Elm
  | ".py" -> Some Python
  | ".go" -> Some Go
  | ".rs" -> Some Rust
  | _ -> None

let server = function
  | Ocaml | Ocaml_interface -> Some "ocaml"
  | Javascript | Typescript -> Some "typescript"
  | Python -> Some "python"
  | Elm -> Some "elm"
  | Go | Rust -> None
