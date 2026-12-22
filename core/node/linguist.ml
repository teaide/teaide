type t =
  | Ocaml [@name "OCaml"]
  | Reason [@name "Reason"]
  | Elm [@name "Elm"]
  | Javascript [@name "JavaScript"]
  | Typescript [@name "TypeScript"]
  | Python [@name "Python"]
  | Go [@name "Go"]
  | Rust [@name "Rust"]
  | C [@name "C"]
  | Cpp [@name "C++"]
  | Csharp [@name "C#"]
  | Java [@name "Java"]
  | Kotlin [@name "Kotlin"]
  | Swift [@name "Swift"]
  | Ruby [@name "Ruby"]
  | Php [@name "PHP"]
  | Haskell [@name "Haskell"]
  | Scala [@name "Scala"]
  | Elixir [@name "Elixir"]
  | Erlang [@name "Erlang"]
  | Clojure [@name "Clojure"]
  | Lua [@name "Lua"]
  | Dart [@name "Dart"]
  | Zig [@name "Zig"]
  | Nix [@name "Nix"]
  | Shell [@name "Shell"]
  | Sql [@name "SQL"]
  | Html [@name "HTML"]
  | Css [@name "CSS"]
[@@deriving to_json] [@@compact_variants]

let of_path path =
  match String.lowercase_ascii (Filename.extension path) with
  | ".ml" | ".mli" | ".mll" | ".mly" -> Some Ocaml
  | ".re" | ".rei" -> Some Reason
  | ".elm" -> Some Elm
  | ".js" | ".jsx" | ".mjs" | ".cjs" -> Some Javascript
  | ".ts" | ".tsx" | ".mts" | ".cts" -> Some Typescript
  | ".py" -> Some Python
  | ".go" -> Some Go
  | ".rs" -> Some Rust
  | ".c" | ".h" -> Some C
  | ".cc" | ".cpp" | ".cxx" | ".hpp" | ".hh" | ".hxx" -> Some Cpp
  | ".cs" -> Some Csharp
  | ".java" -> Some Java
  | ".kt" | ".kts" -> Some Kotlin
  | ".swift" -> Some Swift
  | ".rb" -> Some Ruby
  | ".php" -> Some Php
  | ".hs" -> Some Haskell
  | ".scala" -> Some Scala
  | ".ex" | ".exs" -> Some Elixir
  | ".erl" | ".hrl" -> Some Erlang
  | ".clj" | ".cljs" | ".cljc" -> Some Clojure
  | ".lua" -> Some Lua
  | ".dart" -> Some Dart
  | ".zig" -> Some Zig
  | ".nix" -> Some Nix
  | ".sh" | ".bash" | ".zsh" -> Some Shell
  | ".sql" -> Some Sql
  | ".html" | ".htm" -> Some Html
  | ".css" | ".scss" -> Some Css
  | _ -> None

let readme names = List.find_opt (fun name -> String.starts_with ~prefix:"readme" (String.lowercase_ascii name)) (List.sort String.compare names)
