module Steps exposing (Kind(..), Piece(..), fold, phrase)

{-| The agent's action lines in a thread, and how two or more in a row fold into one summary line ("Read 2 files, ran 1 command"). Pure Elm: the shell draws it in Ui.Chat, and the core's property tests interpret the same module.
-}


{-| What an action did: each kind has its verb on the line and its words in a summary.
-}
type Kind
    = ReadFile
    | Searched
    | Looked
    | Listed
    | Cloned
    | Ran
    | Edited
    | Opened
    | Moved
    | MadeWorktree
    | Used
    | ToolFailed
    | Failed
    | WebSearched
    | WebRead
    | Browsed
    | Progressed


{-| A piece of the thread: a turn drawn on its own, or the turns of two or more action lines in a row under their summary.
-}
type Piece a
    = Alone a
    | Folded { summary : String, first : a, rest : List a }


phrase : Kind -> { verb : String, said : String, one : String, many : String }
phrase kind =
    case kind of
        ReadFile ->
            { verb = "Read", said = "read", one = "file", many = "files" }

        Searched ->
            { verb = "Searched", said = "searched", one = "time", many = "times" }

        Looked ->
            { verb = "Searched", said = "looked for", one = "project", many = "projects" }

        Listed ->
            { verb = "Listed", said = "listed", one = "folder", many = "folders" }

        Cloned ->
            { verb = "Cloned", said = "cloned", one = "repository", many = "repositories" }

        Ran ->
            { verb = "Ran", said = "ran", one = "command", many = "commands" }

        Edited ->
            { verb = "Edited", said = "edited", one = "file", many = "files" }

        Opened ->
            { verb = "Opened", said = "opened", one = "project", many = "projects" }

        Moved ->
            { verb = "Moved", said = "moved", one = "chat", many = "chats" }

        MadeWorktree ->
            { verb = "Made worktree", said = "made", one = "worktree", many = "worktrees" }

        Used ->
            { verb = "Used", said = "used", one = "tool", many = "tools" }

        ToolFailed ->
            { verb = "Used", said = "had", one = "tool failure", many = "tool failures" }

        Failed ->
            { verb = "Failed", said = "failed", one = "program", many = "programs" }

        WebSearched ->
            { verb = "Searched the web", said = "searched the web", one = "time", many = "times" }

        WebRead ->
            { verb = "Read", said = "read", one = "page", many = "pages" }

        Browsed ->
            { verb = "Browser", said = "took", one = "browser step", many = "browser steps" }

        Progressed ->
            { verb = "Updated", said = "recorded", one = "update", many = "updates" }


fold : (a -> Maybe (List Kind)) -> List a -> List (Piece a)
fold lines items =
    let
        summary kinds =
            let
                counted =
                    List.foldl
                        (\kind tally ->
                            if List.any (\( seen, _ ) -> seen == kind) tally then
                                List.map
                                    (\( seen, count ) ->
                                        if seen == kind then
                                            ( seen, count + 1 )

                                        else
                                            ( seen, count )
                                    )
                                    tally

                            else
                                tally ++ [ ( kind, 1 ) ]
                        )
                        []
                        kinds

                text =
                    String.join ", "
                        (List.map
                            (\( kind, count ) ->
                                let
                                    words =
                                        phrase kind
                                in
                                words.said
                                    ++ " "
                                    ++ String.fromInt count
                                    ++ " "
                                    ++ (if count == 1 then
                                            words.one

                                        else
                                            words.many
                                       )
                            )
                            counted
                        )
            in
            String.toUpper (String.left 1 text) ++ String.dropLeft 1 text

        flush run pieces =
            case List.reverse run of
                [] ->
                    pieces

                (( first, _ ) :: rest) as ordered ->
                    let
                        kinds =
                            List.concatMap Tuple.second ordered
                    in
                    if List.length kinds > 1 then
                        Folded { summary = summary kinds, first = first, rest = List.map Tuple.first rest } :: pieces

                    else
                        List.foldl (\( item, _ ) built -> Alone item :: built) pieces ordered

        step item ( run, pieces ) =
            case lines item of
                Just kinds ->
                    ( ( item, kinds ) :: run, pieces )

                Nothing ->
                    ( [], Alone item :: flush run pieces )

        ( last, done ) =
            List.foldl step ( [], [] ) items
    in
    List.reverse (flush last done)
