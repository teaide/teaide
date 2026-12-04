(** A family of languages that one language server serves. *)
type t = Ocaml | Typescript | Python | Clang | Elm

(** A program and the arguments it is started with. *)
type invocation = { program : string; arguments : string list }

(** What keeps a language's server from starting. *)
type absence =
  | Missing of { tried : string list; install : string }  (** None of these programs is on PATH; a command that installs one. *)
  | Lacking of { program : string; install : string }  (** The server is there, but not the program it needs; a command that installs it. *)

(** How to start a language's server, or why it cannot start. *)
type command = Found of invocation | Absent of { wanted : invocation; absence : absence }

(** Why a file gets no language server. *)
type error =
  | Unsuffixed of string  (** A path without an extension. *)
  | Unserved of string  (** An extension no server serves. *)
  | Unavailable of { language : t; absence : absence }

let all = [ Ocaml; Typescript; Python; Clang; Elm ]

let name = function Ocaml -> "ocaml" | Typescript -> "typescript" | Python -> "python" | Clang -> "c" | Elm -> "elm"

let described = function
  | Missing { tried; install } -> [ ("tried", `List (List.map (fun program -> `String program) tried)); ("install", `String install) ]
  | Lacking { program; install } -> [ ("needs", `String program); ("install", `String install) ]

let failure = function
  | Unsuffixed path -> { Tool.code = "no_extension"; id = `String path; text = "No language for a file without an extension: " ^ path }
  | Unserved extension -> { Tool.code = "unknown_extension"; id = `String extension; text = "No language server for " ^ extension ^ " files" }
  | Unavailable { language; absence } ->
      let id = `Assoc (("language", `String (name language)) :: described absence) in
      (match absence with
      | Missing { tried; install } ->
          {
            Tool.code = "server_missing";
            id;
            text = Printf.sprintf "No %s language server (tried %s); install one with: %s" (name language) (String.concat ", " tried) install;
          }
      | Lacking { program; install } ->
          {
            Tool.code = "server_lacks_program";
            id;
            text = Printf.sprintf "The %s language server needs %s, which is missing; install it with: %s" (name language) program install;
          })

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
  | "" -> Error (`Language (Unsuffixed path))
  | extension -> Error (`Language (Unserved extension))

let options = function
  | Typescript ->
      `Assoc
        [
          ( "preferences",
            `Assoc
              [
                ("includeInlayParameterNameHints", `String "literals");
                ("includeInlayParameterNameHintsWhenArgumentMatchesName", `Bool false);
                ("includeInlayFunctionParameterTypeHints", `Bool true);
                ("includeInlayVariableTypeHints", `Bool true);
                ("includeInlayVariableTypeHintsWhenTypeMatchesName", `Bool false);
                ("includeInlayPropertyDeclarationTypeHints", `Bool true);
                ("includeInlayFunctionLikeReturnTypeHints", `Bool true);
                ("includeInlayEnumMemberValueHints", `Bool true);
              ] );
        ]
  | Ocaml -> `Assoc [ ("inlayHints", `Assoc [ ("hintLetBindings", `Bool true); ("hintPatternVariables", `Bool false) ]) ]
  | Python | Clang | Elm -> `Null

let settings = function
  | Ocaml ->
      `Assoc
        [ ("inlayHints", `Assoc [ ("hintLetBindings", `Bool true); ("hintPatternVariables", `Bool false); ("hintFunctionParams", `Bool true) ]) ]
  | Typescript | Python | Clang | Elm -> `Null

let markers = function
  | Ocaml -> [ "dune-project"; "dune" ]
  | Typescript -> [ "tsconfig.json"; "jsconfig.json"; "package.json" ]
  | Python -> [ "pyproject.toml"; "setup.py"; "requirements.txt"; "pyrightconfig.json" ]
  | Clang -> [ "compile_commands.json"; "compile_flags.txt"; "CMakeLists.txt"; ".clangd" ]
  | Elm -> [ "elm.json" ]

let command ~root language =
  let first, fallbacks, install, needs =
    match language with
    | Ocaml -> ({ program = "ocamllsp"; arguments = [] }, [], "opam install ocaml-lsp-server", None)
    | Typescript ->
        ( { program = "typescript-language-server"; arguments = [ "--stdio" ] },
          [ { program = "npx"; arguments = [ "-y"; "-p"; "typescript@5"; "-p"; "typescript-language-server"; "typescript-language-server"; "--stdio" ] } ],
          "npm install -g typescript typescript-language-server",
          None )
    | Python ->
        ( { program = "basedpyright-langserver"; arguments = [ "--stdio" ] },
          [
            { program = "pyright-langserver"; arguments = [ "--stdio" ] };
            { program = "npx"; arguments = [ "-y"; "-p"; "pyright"; "pyright-langserver"; "--stdio" ] };
          ],
          "npm install -g pyright",
          None )
    | Clang -> ({ program = "clangd"; arguments = [] }, [], "xcode-select --install", None)
    | Elm ->
        ( { program = "elm-language-server"; arguments = [ "--stdio" ] },
          [ { program = "npx"; arguments = [ "-y"; "@elm-tooling/elm-language-server"; "--stdio" ] } ],
          "npm install -g @elm-tooling/elm-language-server",
          Some ("elm", "npm install -g elm") )
  in
  let directories =
    List.map (List.fold_left Filename.concat root) [ [ "node_modules"; ".bin" ]; [ ".venv"; "bin" ]; [ "venv"; "bin" ] ]
    @ String.split_on_char ':' (Option.value ~default:"" (Sys.getenv_opt "PATH"))
  in
  let located program =
    List.find_map
      (fun directory ->
        let path = Filename.concat directory program in
        match Unix.access path [ Unix.X_OK ] with () -> Some path | exception Unix.Unix_error _ -> None)
      directories
  in
  let found =
    Option.value
      ~default:
        (Absent { wanted = first; absence = Missing { tried = List.map (fun candidate -> candidate.program) (first :: fallbacks); install } })
      (List.find_map
         (fun candidate -> Option.map (fun program -> Found { candidate with program }) (located candidate.program))
         (first :: fallbacks))
  in
  Option.fold ~none:found
    ~some:(fun (program, install) ->
      Option.fold ~none:(Absent { wanted = first; absence = Lacking { program; install } }) ~some:(fun _ -> found) (located program))
    needs
