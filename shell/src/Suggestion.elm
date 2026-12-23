module Suggestion exposing (Closure(..), Line(..), Marked, Suggestion, Target(..), asked, counts, fromDiff, fromSuggestion, marked, request)

{-| A change an agent suggests in a `suggestion` or a `diff` fence: the file it is for, its lines, the words that start an agent on it, and how those words read in the chat.
-}

import Place


{-| Whether the fence has ended, or its text is still coming.
-}
type Closure
    = Growing
    | Whole


type Line
    = Kept String
    | Added String
    | Removed String
    | Skipped


{-| The file the change is for: not said, inside the project, or somewhere TeaIDE will not touch.
-}
type Target
    = Unnamed
    | Inside Place.Path
    | Outside String


type alias Suggestion =
    { target : Target, lines : List Line, closure : Closure }


{-| A line with the part of it that differs from the line it replaces, as offsets into its text.
-}
type alias Marked =
    { line : Line, mark : Maybe { from : Int, to : Int } }


targeted : Maybe String -> String -> Target
targeted root name =
    if name == "" then
        Unnamed

    else
        Maybe.withDefault (Outside name) (Maybe.map Inside (Place.inside root name))


signed : String -> Line
signed line =
    let
        rest =
            String.dropLeft 1 line
    in
    case String.left 1 line of
        "+" ->
            Added rest

        "-" ->
            Removed rest

        " " ->
            Kept rest

        _ ->
            if String.startsWith "@@" line then
                Skipped

            else
                Kept line


fromSuggestion : Maybe String -> String -> List String -> Closure -> Suggestion
fromSuggestion root name body closure =
    let
        first line =
            String.left 1 line

        reads =
            List.any (\line -> List.member (first line) [ "+", "-" ]) body
                && List.all (\line -> List.member (first line) [ "+", "-", " ", "" ] || String.startsWith "@@" line) body
    in
    { target = targeted root name
    , lines =
        if reads then
            List.map signed body

        else
            List.map Added body
    , closure = closure
    }


fromDiff : Maybe String -> String -> List String -> Closure -> List Suggestion
fromDiff root name body closure =
    let
        side prefix header =
            let
                path =
                    Maybe.withDefault "" (List.head (String.split "\t" (String.dropLeft 4 header)))
            in
            if String.startsWith prefix path then
                String.dropLeft 2 path

            else
                path

        named old new =
            if side "b/" new == "/dev/null" then
                side "a/" old

            else
                side "b/" new

        closed target lines done =
            if List.isEmpty lines then
                done

            else
                { target = target, lines = List.reverse lines, closure = closure } :: done

        walk left target lines done =
            case left of
                [] ->
                    List.reverse (closed target lines done)

                line :: rest ->
                    if String.startsWith "diff --git " line then
                        walk (headless rest) target [] (closed target lines done)

                    else
                        case rest of
                            next :: after ->
                                if String.startsWith "--- " line && String.startsWith "+++ " next then
                                    walk after (targeted root (named line next)) [] (closed target lines done)

                                else
                                    walk rest target (taken line lines) done

                            [] ->
                                if closure == Growing && String.startsWith "--- " line then
                                    walk [] target lines done

                                else
                                    walk [] target (taken line lines) done

        taken line lines =
            if String.startsWith "\\" line then
                lines

            else
                signed line :: lines

        headless left =
            case left of
                line :: rest ->
                    if String.startsWith "--- " line || String.startsWith "@@" line || String.startsWith "diff --git " line then
                        left

                    else
                        headless rest

                [] ->
                    []
    in
    case walk body (targeted root name) [] [] of
        [] ->
            [ { target = targeted root name, lines = [], closure = closure } ]

        found ->
            found


counts : Suggestion -> { added : Int, removed : Int }
counts suggestion =
    List.foldl
        (\line tally ->
            case line of
                Added _ ->
                    { tally | added = tally.added + 1 }

                Removed _ ->
                    { tally | removed = tally.removed + 1 }

                Kept _ ->
                    tally

                Skipped ->
                    tally
        )
        { added = 0, removed = 0 }
        suggestion.lines


marked : List Line -> List Marked
marked lines =
    let
        plain line =
            { line = line, mark = Nothing }

        shared one other =
            let
                along left right count =
                    case ( left, right ) of
                        ( a :: as_, b :: bs ) ->
                            if a == b then
                                along as_ bs (count + 1)

                            else
                                count

                        _ ->
                            count
            in
            along one other 0

        wordy c =
            Char.isAlphaNum c || c == '_'

        snapped one other count =
            let
                before =
                    List.reverse (List.take count one)

                trailing chars =
                    case chars of
                        c :: rest ->
                            if wordy c then
                                1 + trailing rest

                            else
                                0

                        [] ->
                            0

                splits chars =
                    Maybe.withDefault False (Maybe.map wordy (List.head (List.drop count chars)))
            in
            if splits one || splits other then
                count - trailing before

            else
                count

        paired gone came =
            let
                old =
                    String.toList gone

                new =
                    String.toList came

                start =
                    snapped old new (shared old new)

                rest chars =
                    List.reverse (List.drop start chars)

                end =
                    snapped (rest old) (rest new) (shared (rest old) (rest new))

                size chars =
                    String.length (String.fromList chars)

                within text chars =
                    let
                        from =
                            size (List.take start chars)

                        to =
                            String.length text - size (List.take end (rest chars))
                    in
                    if from < to && String.trim (String.left from text ++ String.dropLeft to text) /= "" then
                        Just { from = from, to = to }

                    else
                        Nothing
            in
            ( { line = Removed gone, mark = within gone old }, { line = Added came, mark = within came new } )

        settled gone came done =
            if List.length gone == List.length came then
                let
                    pairs =
                        List.map2 paired gone came
                in
                List.map Tuple.second pairs ++ List.map Tuple.first pairs ++ done

            else
                List.map (Added >> plain) came ++ List.map (Removed >> plain) gone ++ done

        walk left gone came done =
            case ( left, came ) of
                ( (Removed text) :: rest, [] ) ->
                    walk rest (text :: gone) [] done

                ( (Added text) :: rest, _ ) ->
                    walk rest gone (text :: came) done

                ( [], _ ) ->
                    List.reverse (settled gone came done)

                ( (Removed text) :: rest, _ ) ->
                    walk rest [ text ] [] (settled gone came done)

                ( line :: rest, _ ) ->
                    walk rest [] [] (plain line :: settled gone came done)
    in
    walk lines [] [] []


opening : String
opening =
    "Apply this suggested change"


request : Suggestion -> Maybe String
request suggestion =
    let
        written line =
            case line of
                Kept text ->
                    " " ++ text

                Added text ->
                    "+" ++ text

                Removed text ->
                    "-" ++ text

                Skipped ->
                    "@@"

        body =
            String.join "\n" (List.map written suggestion.lines)

        fence ticks =
            if String.contains ticks body then
                fence (ticks ++ "`")

            else
                ticks

        ordered place =
            opening ++ place ++ ":\n\n" ++ fence "```" ++ "diff\n" ++ body ++ "\n" ++ fence "```"

        tally =
            counts suggestion
    in
    case ( suggestion.closure, suggestion.target, tally.added + tally.removed ) of
        ( _, _, 0 ) ->
            Nothing

        ( Growing, _, _ ) ->
            Nothing

        ( Whole, Outside _, _ ) ->
            Nothing

        ( Whole, Unnamed, _ ) ->
            Just (ordered "")

        ( Whole, Inside path, _ ) ->
            Just (ordered (" to " ++ Place.spoken path))


asked : String -> Maybe String
asked text =
    let
        after prefix whole =
            if String.startsWith prefix whole then
                Just (String.dropLeft (String.length prefix) whole)

            else
                Nothing

        words =
            Maybe.withDefault text (after "Do it: " text)

        fenced rest =
            let
                ticks =
                    String.left (String.length rest - String.length (trimmed rest)) rest

                trimmed left =
                    Maybe.withDefault left (Maybe.map trimmed (after "`" left))
            in
            case String.split ticks (trimmed rest) of
                [ _, "" ] ->
                    after "diff\n" (trimmed rest)

                _ ->
                    Nothing

        named place =
            if place == "" then
                Just "Apply the suggested change"

            else
                Maybe.map (\path -> "Apply the change to " ++ path) (after " to " place)
    in
    case Maybe.map (String.split ":\n\n```") (after opening words) of
        Just (place :: body) ->
            if String.contains "\n" place then
                Nothing

            else
                Maybe.andThen (\_ -> named place) (fenced ("```" ++ String.join ":\n\n```" body))

        _ ->
            Nothing
