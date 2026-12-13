module Changes exposing (Changes, changed, empty, received, source)

{-| The person's own changes in the working tree, as git_changes last told them: a path a chat names opens as its changes when the working tree changed it, and as the file otherwise. The agents' worktrees never show here: they live under .teaide/worktrees, which git ignores.
-}

import Json.Decode as Decode


{-| The working tree's changed paths, before git_changes answers or once it could not be read.
-}
type Changes
    = Unread
    | Read (List String)
    | Unreadable


empty : Changes
empty =
    Unread


source : String
source =
    "mcp:git/git_changes?{}"


received : Decode.Value -> Changes
received value =
    Result.withDefault Unreadable (Decode.decodeValue (Decode.map Read (Decode.field "files" (Decode.list (Decode.field "path" Decode.string)))) value)


changed : String -> Changes -> Maybe String
changed path changes =
    case changes of
        Read paths ->
            if List.member path paths then
                Just path

            else
                Nothing

        Unread ->
            Nothing

        Unreadable ->
            Nothing
