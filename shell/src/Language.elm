module Language exposing (Language, grammar, label, ofFile, ofFence)

{-| The language a fence or a file is written in: the words its bar shows and the grammar that colours it.
-}


{-| A language TeaIDE can colour, or the words a fence says instead.
-}
type Language
    = Known { grammar : String, label : String }
    | Other String


known : List { grammar : String, label : String, words : List String }
known =
    [ { grammar = "ocaml", label = "OCaml", words = [ "ocaml", "ml", "mli" ] }
    , { grammar = "elm", label = "Elm", words = [ "elm" ] }
    , { grammar = "typescript", label = "TypeScript", words = [ "typescript", "ts", "mts", "cts" ] }
    , { grammar = "tsx", label = "TSX", words = [ "tsx" ] }
    , { grammar = "javascript", label = "JavaScript", words = [ "javascript", "js", "mjs", "cjs" ] }
    , { grammar = "jsx", label = "JSX", words = [ "jsx" ] }
    , { grammar = "json", label = "JSON", words = [ "json", "jsonc" ] }
    , { grammar = "css", label = "CSS", words = [ "css", "scss" ] }
    , { grammar = "markdown", label = "Markdown", words = [ "markdown", "md", "mdx" ] }
    , { grammar = "python", label = "Python", words = [ "python", "py", "pyi" ] }
    , { grammar = "shell", label = "Shell", words = [ "shell", "sh", "bash", "zsh", "console" ] }
    , { grammar = "yaml", label = "YAML", words = [ "yaml", "yml" ] }
    , { grammar = "toml", label = "TOML", words = [ "toml" ] }
    , { grammar = "sql", label = "SQL", words = [ "sql" ] }
    , { grammar = "go", label = "Go", words = [ "go" ] }
    , { grammar = "rust", label = "Rust", words = [ "rust", "rs" ] }
    , { grammar = "ruby", label = "Ruby", words = [ "ruby", "rb" ] }
    , { grammar = "swift", label = "Swift", words = [ "swift" ] }
    , { grammar = "haskell", label = "Haskell", words = [ "haskell", "hs" ] }
    , { grammar = "html", label = "HTML", words = [ "html" ] }
    , { grammar = "xml", label = "XML", words = [ "xml", "svg" ] }
    , { grammar = "c", label = "C", words = [ "c", "h" ] }
    , { grammar = "cpp", label = "C++", words = [ "cpp", "c++", "cc", "hpp" ] }
    , { grammar = "java", label = "Java", words = [ "java" ] }
    , { grammar = "kotlin", label = "Kotlin", words = [ "kotlin", "kt" ] }
    , { grammar = "csharp", label = "C#", words = [ "csharp", "c#", "cs" ] }
    , { grammar = "dockerfile", label = "Dockerfile", words = [ "dockerfile" ] }
    ]


ofFence : String -> Language
ofFence info =
    let
        word =
            Maybe.withDefault "" (List.head (String.words info))
    in
    known
        |> List.filter (\each -> List.member (String.toLower word) each.words)
        |> List.head
        |> Maybe.map (\each -> Known { grammar = each.grammar, label = each.label })
        |> Maybe.withDefault (Other word)


ofFile : String -> Language
ofFile path =
    ofFence (Maybe.withDefault "" (List.head (List.reverse (String.split "." (Maybe.withDefault "" (List.head (List.reverse (String.split "/" path))))))))


label : Language -> String
label language =
    case language of
        Known each ->
            each.label

        Other "" ->
            "Text"

        Other word ->
            word


grammar : Language -> String
grammar language =
    case language of
        Known each ->
            each.grammar

        Other _ ->
            ""
