module Asked exposing (Asked(..), read)

{-| What the start field holds when no project is open, read once as it is typed: a recent project by name after @, a folder path, a git URL, an SSH target, or words to match. Pure Elm on strings: the shell compiles it, and the core's property tests interpret the same module.
-}


type Asked
    = Mention String
    | FolderPath String
    | GitUrl String
    | SshTarget String
    | Words String


read : String -> Asked
read text =
    let
        trimmed =
            String.trim text

        startsWithAny prefixes =
            List.any (\prefix -> String.startsWith prefix trimmed) prefixes
    in
    if String.startsWith "@" trimmed then
        Mention (String.trim (String.dropLeft 1 trimmed))

    else if startsWithAny [ "https://", "http://", "ssh://", "git://", "git@", "file://" ] || String.endsWith ".git" trimmed then
        GitUrl trimmed

    else if startsWithAny [ "/", "~", "./", "../" ] then
        FolderPath trimmed

    else if String.contains "@" trimmed && not (String.contains " " trimmed) then
        SshTarget trimmed

    else
        Words trimmed
