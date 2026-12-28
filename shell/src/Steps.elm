module Steps exposing (Kind(..), Line(..), Piece(..), fold, lasted, mark, phrase)

{-| The agent's action lines in a thread, and how two or more in a row fold into one summary line ("Worked for 34 s, 6 steps", or "Read 2 files, ran 1 command" when words part them). Pure Elm: the shell draws it in Ui.Chat, and the core's property tests interpret the same module.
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
    | SwitchedModel
    | Used
    | ToolFailed
    | Failed
    | WebSearched
    | WebRead
    | Browsed


{-| What a turn is to the folding: the person's words, the answer that ends a turn and how many seconds the turn took, a step with the rows it is drawn as and the kind of each thing it did, what the agent does now, or anything else.
-}
type Line
    = Asks
    | Answers (Maybe Float)
    | Step { rows : Int, kinds : List Kind }
    | Now
    | Words


{-| A piece of the thread: a turn drawn on its own, the turns of two or more steps in a row under their summary, or what the agent does now under the steps before it, the last two of them in sight.
-}
type Piece a
    = Alone a
    | Folded { summary : String, first : a, rest : List a }
    | UnderWay { earlier : List a, recent : List a, now : a }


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

        SwitchedModel ->
            { verb = "Switched", said = "switched", one = "model", many = "models" }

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


{-| The glyph of a kind and the tone it is drawn in.
-}
mark : Kind -> { tone : String, glyph : String }
mark kind =
    case kind of
        ReadFile ->
            { tone = "read", glyph = "document" }

        WebRead ->
            { tone = "read", glyph = "document" }

        Searched ->
            { tone = "read", glyph = "search" }

        Looked ->
            { tone = "read", glyph = "search" }

        WebSearched ->
            { tone = "read", glyph = "search" }

        Listed ->
            { tone = "read", glyph = "folder" }

        Browsed ->
            { tone = "read", glyph = "view" }

        Ran ->
            { tone = "ran", glyph = "terminal" }

        Used ->
            { tone = "ran", glyph = "plug" }

        ToolFailed ->
            { tone = "ran", glyph = "plug" }

        Failed ->
            { tone = "ran", glyph = "terminal" }

        Cloned ->
            { tone = "edit", glyph = "branch" }

        MadeWorktree ->
            { tone = "edit", glyph = "branch" }

        SwitchedModel ->
            { tone = "plain", glyph = "bot" }

        Edited ->
            { tone = "edit", glyph = "edit" }

        Opened ->
            { tone = "plain", glyph = "folder" }

        Moved ->
            { tone = "plain", glyph = "arrow--right" }


fold : (a -> Line) -> List a -> List (Piece a)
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

        flush words run pieces =
            case List.reverse run of
                [] ->
                    pieces

                (( first, _ ) :: rest) as ordered ->
                    let
                        rows =
                            List.sum (List.map (Tuple.second >> .rows) ordered)
                    in
                    if rows > 1 then
                        Folded { summary = Maybe.withDefault (summary (List.concatMap (Tuple.second >> .kinds) ordered)) (Maybe.map (\say -> say rows) words), first = first, rest = List.map Tuple.first rest } :: pieces

                    else
                        List.foldl (\( item, _ ) built -> Alone item :: built) pieces ordered

        worked seconds =
            if seconds >= 1 then
                Just (\rows -> "Worked for " ++ lasted seconds ++ ", " ++ String.fromInt rows ++ " steps")

            else
                Nothing

        step item { run, turn, pieces } =
            case lines item of
                Step taken ->
                    { run = ( item, taken ) :: run, turn = turn, pieces = pieces }

                Now ->
                    let
                        before =
                            List.map Tuple.first run
                    in
                    { run = [], turn = Broken, pieces = UnderWay { earlier = List.reverse (List.drop 2 before), recent = List.reverse (List.take 2 before), now = item } :: pieces }

                Asks ->
                    { run = [], turn = Unbroken, pieces = Alone item :: flush Nothing run pieces }

                Answers seconds ->
                    let
                        words =
                            case turn of
                                Unbroken ->
                                    Maybe.andThen worked seconds

                                Broken ->
                                    Nothing
                    in
                    { run = [], turn = Broken, pieces = Alone item :: flush words run pieces }

                Words ->
                    { run = [], turn = Broken, pieces = Alone item :: flush Nothing run pieces }

        last =
            List.foldl step { run = [], turn = Broken, pieces = [] } items
    in
    List.reverse (flush Nothing last.run last.pieces)


{-| Whether the turn has been nothing but steps since the person's words.
-}
type Turn
    = Unbroken
    | Broken


lasted : Float -> String
lasted seconds =
    let
        whole =
            max 1 (floor seconds)
    in
    if whole < 60 then
        String.fromInt whole ++ " s"

    else
        String.fromInt (whole // 60) ++ " min " ++ String.padLeft 2 '0' (String.fromInt (modBy 60 whole)) ++ " s"
