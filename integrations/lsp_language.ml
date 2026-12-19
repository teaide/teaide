open Jsonkit.Primitives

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

(** What keeps a language's server from starting, as a client reads it. *)
type said = {
  language : string option; [@option] [@drop_default]
  tried : string list option; [@option] [@drop_default]
  needs : string option; [@option] [@drop_default]
  install : string;
}
[@@deriving to_json]

let described ?language = function
  | Missing { tried; install } -> { language; tried = Some tried; needs = None; install }
  | Lacking { program; install } -> { language; tried = None; needs = Some program; install }

let failure = function
  | Unsuffixed path -> { Tool.code = "no_extension"; id = Tool.Named path; text = "No language for a file without an extension: " ^ path }
  | Unserved extension -> { Tool.code = "unknown_extension"; id = Tool.Named extension; text = "No language server for " ^ extension ^ " files" }
  | Unavailable { language; absence } ->
      let id = Tool.Described (said_to_json (described ~language:(name language) absence)) in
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

(** What typescript-language-server is asked to show as inlay hints. *)
type preferences = {
  parameter_names : string; [@key "includeInlayParameterNameHints"]
  parameter_names_matching : bool; [@key "includeInlayParameterNameHintsWhenArgumentMatchesName"]
  function_parameter_types : bool; [@key "includeInlayFunctionParameterTypeHints"]
  variable_types : bool; [@key "includeInlayVariableTypeHints"]
  variable_types_matching : bool; [@key "includeInlayVariableTypeHintsWhenTypeMatchesName"]
  property_types : bool; [@key "includeInlayPropertyDeclarationTypeHints"]
  return_types : bool; [@key "includeInlayFunctionLikeReturnTypeHints"]
  enum_values : bool; [@key "includeInlayEnumMemberValueHints"]
}
[@@deriving to_json]

type typescript = { preferences : preferences } [@@deriving to_json]

(** What ocamllsp is asked to show as inlay hints. *)
type hints = {
  let_bindings : bool; [@key "hintLetBindings"]
  pattern_variables : bool; [@key "hintPatternVariables"]
  function_params : bool option; [@key "hintFunctionParams"] [@option] [@drop_default]
}
[@@deriving to_json]

type ocaml = { inlay_hints : hints [@key "inlayHints"] } [@@deriving to_json]

let options = function
  | Typescript ->
      Some
        (typescript_to_json
           {
             preferences =
               {
                 parameter_names = "literals";
                 parameter_names_matching = false;
                 function_parameter_types = true;
                 variable_types = true;
                 variable_types_matching = false;
                 property_types = true;
                 return_types = true;
                 enum_values = true;
               };
           })
  | Ocaml -> Some (ocaml_to_json { inlay_hints = { let_bindings = true; pattern_variables = false; function_params = None } })
  | Python | Clang | Elm -> None

let settings = function
  | Ocaml -> Some (ocaml_to_json { inlay_hints = { let_bindings = true; pattern_variables = false; function_params = Some true } })
  | Typescript | Python | Clang | Elm -> None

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
