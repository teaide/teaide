(** A family of languages that one language server serves. *)
type t = Ocaml | Typescript | Python | Clang | Elm

(** A program and the arguments it is started with. *)
type invocation = { program : string; arguments : string list }

(** How to start a language's server, or what is missing and how to install it. *)
type command = Found of invocation | Missing of invocation * string

let all = [ Ocaml; Typescript; Python; Clang; Elm ]

let name = function Ocaml -> "ocaml" | Typescript -> "typescript" | Python -> "python" | Clang -> "c" | Elm -> "elm"

let of_path path =
  match String.lowercase_ascii (Filename.extension path) with
  | ".ml" -> Ok (Ocaml, "ocaml")
  | ".mli" -> Ok (Ocaml, "ocaml.interface")
  | ".mll" -> Ok (Ocaml, "ocaml.ocamllex")
  | ".mly" -> Ok (Ocaml, "ocaml.menhir")
  | ".ts" | ".mts" | ".cts" -> Ok (Typescript, "typescript")
  | ".tsx" -> Ok (Typescript, "typescriptreact")
  | ".js" | ".mjs" | ".cjs" -> Ok (Typescript, "javascript")
  | ".jsx" -> Ok (Typescript, "javascriptreact")
  | ".py" | ".pyi" -> Ok (Python, "python")
  | ".c" | ".h" -> Ok (Clang, "c")
  | ".cc" | ".cpp" | ".cxx" | ".hpp" | ".hh" | ".hxx" -> Ok (Clang, "cpp")
  | ".elm" -> Ok (Elm, "elm")
  | "" -> Error ("Не знаю, на каком языке файл без расширения: " ^ path)
  | extension -> Error ("Нет языкового сервера для файлов " ^ extension)

let markers = function
  | Ocaml -> [ "dune-project"; "dune" ]
  | Typescript -> [ "tsconfig.json"; "jsconfig.json"; "package.json" ]
  | Python -> [ "pyproject.toml"; "setup.py"; "requirements.txt"; "pyrightconfig.json" ]
  | Clang -> [ "compile_commands.json"; "compile_flags.txt"; "CMakeLists.txt"; ".clangd" ]
  | Elm -> [ "elm.json" ]

let command language =
  let first, fallbacks, hint, needs =
    match language with
    | Ocaml -> ({ program = "ocamllsp"; arguments = [] }, [], "Не найден ocamllsp: установите его командой opam install ocaml-lsp-server", None)
    | Typescript ->
        ( { program = "typescript-language-server"; arguments = [ "--stdio" ] },
          [ { program = "npx"; arguments = [ "-y"; "-p"; "typescript@5"; "-p"; "typescript-language-server"; "typescript-language-server"; "--stdio" ] } ],
          "Не найден typescript-language-server и нет npx: установите Node.js",
          None )
    | Python ->
        ( { program = "basedpyright-langserver"; arguments = [ "--stdio" ] },
          [
            { program = "pyright-langserver"; arguments = [ "--stdio" ] };
            { program = "npx"; arguments = [ "-y"; "-p"; "pyright"; "pyright-langserver"; "--stdio" ] };
          ],
          "Не найден pyright-langserver и нет npx: установите Node.js или pyright",
          None )
    | Clang -> ({ program = "clangd"; arguments = [] }, [], "Не найден clangd: установите LLVM или Xcode Command Line Tools", None)
    | Elm ->
        ( { program = "elm-language-server"; arguments = [ "--stdio" ] },
          [ { program = "npx"; arguments = [ "-y"; "@elm-tooling/elm-language-server"; "--stdio" ] } ],
          "Не найден elm-language-server и нет npx: установите Node.js",
          Some ("elm", "Elm-сервер не работает без компилятора elm, а его нет: установите elm (npm install -g elm)") )
  in
  let directories = String.split_on_char ':' (Option.value ~default:"" (Sys.getenv_opt "PATH")) in
  let located program =
    List.find_map
      (fun directory ->
        let path = Filename.concat directory program in
        match Unix.access path [ Unix.X_OK ] with () -> Some path | exception Unix.Unix_error _ -> None)
      directories
  in
  let found =
    Option.value ~default:(Missing (first, hint))
      (List.find_map
         (fun candidate -> Option.map (fun program -> Found { candidate with program }) (located candidate.program))
         (first :: fallbacks))
  in
  Option.fold ~none:found
    ~some:(fun (program, why) -> Option.fold ~none:(Missing (first, why)) ~some:(fun _ -> found) (located program))
    needs
