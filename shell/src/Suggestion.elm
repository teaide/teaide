module Suggestion exposing (Closure(..), Elsewhere, Line(..), Marked, Part, Suggestion, Target(..), asked, counts, differing, fromDiff, fromSuggestion, marked, request, sameIn)

{-| A change an agent suggests in a `suggestion` or a `diff` fence: the file it is for, its lines, the words that start an agent on it, and how those words read in the chat.
-}

import Place


{-| Whether the fence has ended, or its text is still coming.
-}
type Closure
    = Growing
    | Whole


{-| A line of the change, or a jump to the line numbers, before and after, that a diff's `@@` names.
-}
type Line
    = Kept String
    | Added String
    | Removed String
    | Skipped (Maybe { old : Int, new : Int })


{-| The file the change is for: not said, inside the project, or somewhere TeaIDE will not touch.
-}
type Target
    = Unnamed
    | Inside Place.Path
    | Outside String


{-| The change, and the line of the file its first line stands on, when it is known.
-}
type alias Suggestion =
    { target : Target, at : Maybe Int, lines : List Line, closure : Closure }


{-| Another place with the same problem: where, what is wrong there in a few words, and its code.
-}
type alias Elsewhere =
    { place : Place.Place, words : String, code : String }


{-| A part of a line, as offsets into its text.
-}
type alias Part =
    { from : Int, to : Int }


{-| A line with its number in the file and the parts of it that differ from the line it stands against.
-}
type alias Marked =
    { line : Line, number : Maybe Int, marks : List Part }


targeted : Maybe String -> String -> Target
targeted root name =
    if name == "" then
        Unnamed

    else
        Maybe.withDefault (Outside name) (Maybe.map Inside (Place.inside root name))


jump : String -> Maybe { old : Int, new : Int }
jump line =
    let
        numbered sign word =
            if String.startsWith sign word then
                Maybe.andThen String.toInt (List.head (String.split "," (String.dropLeft 1 word)))

            else
                Nothing
    in
    case String.words line of
        "@@" :: old :: new :: _ ->
            Maybe.map2 (\before after -> { old = before, new = after }) (numbered "-" old) (numbered "+" new)

        _ ->
            Nothing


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
                Skipped (jump line)

            else
                Kept line


fromSuggestion : Maybe String -> String -> List String -> Closure -> Suggestion
fromSuggestion root name body closure =
    let
        first line =
            String.left 1 line

        placed =
            if String.contains ":" name then
                Maybe.map Place.file (Place.linked root name)

            else
                Nothing

        reads =
            List.any (\line -> List.member (first line) [ "+", "-" ]) body
                && List.all (\line -> List.member (first line) [ "+", "-", " ", "" ] || String.startsWith "@@" line) body
    in
    { target = Maybe.withDefault (targeted root name) (Maybe.map (Tuple.first >> Inside) placed)
    , at = Maybe.map Tuple.second placed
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
                { target = target, at = Nothing, lines = List.reverse lines, closure = closure } :: done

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
            [ { target = targeted root name, at = Nothing, lines = [], closure = closure } ]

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

                Skipped _ ->
                    tally
        )
        { added = 0, removed = 0 }
        suggestion.lines


pieces : String -> List String
pieces text =
    let
        wordy c =
            Char.isAlphaNum c || c == '_'

        go chars word done =
            case chars of
                c :: rest ->
                    if wordy c then
                        go rest (c :: word) done

                    else
                        go rest [] (String.fromChar c :: ended word done)

                [] ->
                    List.reverse (ended word done)

        ended word done =
            if List.isEmpty word then
                done

            else
                String.fromList (List.reverse word) :: done
    in
    go (String.toList text) [] []


{-| A run of a line's text that both lines have, or that only one of them does.
-}
type Run
    = Same String
    | Only { old : String, new : String }


differing : String -> String -> { old : List Part, new : List Part }
differing old new =
    let
        along left right =
            case ( left, right ) of
                ( a :: as_, b :: bs ) ->
                    if a == b then
                        1 + along as_ bs

                    else
                        0

                _ ->
                    0

        before =
            pieces old

        after =
            pieces new

        start =
            along before after

        end =
            along (List.reverse (List.drop start before)) (List.reverse (List.drop start after))

        middle all =
            List.take (List.length all - start - end) (List.drop start all)

        ( gone, came ) =
            ( middle before, middle after )

        longest =
            let
                row piece ( above, _ ) =
                    let
                        step ( other, diagonal, up ) ( left, cells ) =
                            let
                                best =
                                    if piece == other then
                                        let
                                            ( count, path ) =
                                                diagonal
                                        in
                                        ( count + String.length piece, piece :: path )

                                    else if Tuple.first up >= Tuple.first left then
                                        up

                                    else
                                        left
                            in
                            ( best, best :: cells )

                        made =
                            List.reverse (Tuple.second (List.foldl step ( ( 0, [] ), [] ) (List.map3 (\other diagonal up -> ( other, diagonal, up )) came (( 0, [] ) :: above) above)))
                    in
                    ( made, Maybe.withDefault ( 0, [] ) (List.head (List.reverse made)) )
            in
            if List.length gone * List.length came > 10000 then
                []

            else
                List.reverse (Tuple.second (Tuple.second (List.foldl row ( List.map (\_ -> ( 0, [] )) came, ( 0, [] ) ) gone)))

        until piece left =
            case left of
                next :: rest ->
                    if next == piece then
                        ( [], rest )

                    else
                        Tuple.mapFirst ((::) next) (until piece rest)

                [] ->
                    ( [], [] )

        aligned common left right =
            case common of
                piece :: rest ->
                    let
                        ( dropped, left_ ) =
                            until piece left

                        ( added, right_ ) =
                            until piece right
                    in
                    Only { old = String.concat dropped, new = String.concat added } :: Same piece :: aligned rest left_ right_

                [] ->
                    [ Only { old = String.concat left, new = String.concat right } ]

        gathered runs =
            case runs of
                (Same a) :: (Only only) :: (Same b) :: rest ->
                    if only.old == "" && only.new == "" then
                        gathered (Same (a ++ b) :: rest)

                    else
                        Same a :: gathered (Only only :: Same b :: rest)

                run :: rest ->
                    run :: gathered rest

                [] ->
                    []

        settled runs =
            case runs of
                (Only a) :: (Same between) :: (Only b) :: rest ->
                    if String.length (String.trim between) < 3 && a /= { old = "", new = "" } && b /= { old = "", new = "" } then
                        settled (Only { old = a.old ++ between ++ b.old, new = a.new ++ between ++ b.new } :: rest)

                    else
                        Only a :: Same between :: settled (Only b :: rest)

                _ ->
                    runs

        parts side from runs =
            case runs of
                (Same text) :: rest ->
                    parts side (from + String.length text) rest

                (Only only) :: rest ->
                    let
                        text =
                            side only

                        to =
                            from + String.length text
                    in
                    if String.trim text /= "" then
                        { from = to - String.length (String.trimLeft text), to = from + String.length (String.trimRight text) } :: parts side to rest

                    else if to > from then
                        { from = from, to = to } :: parts side to rest

                    else
                        parts side to rest

                [] ->
                    []

        runs_ =
            settled (gathered (aligned longest gone came))

        offset =
            String.length (String.concat (List.take start before))

        shown text found =
            if found == [ { from = 0, to = String.length text } ] then
                []

            else
                found
    in
    { old = shown old (parts .old offset runs_), new = shown new (parts .new offset runs_) }


marked : Suggestion -> List Marked
marked suggestion =
    let
        margin =
            let
                width line =
                    case line of
                        Skipped _ ->
                            Nothing

                        Kept text ->
                            indent text

                        Added text ->
                            indent text

                        Removed text ->
                            indent text

                indent text =
                    if String.trim text == "" then
                        Nothing

                    else
                        Just (String.length text - String.length (dedented text))

                dedented text =
                    if String.startsWith " " text then
                        dedented (String.dropLeft 1 text)

                    else
                        text
            in
            Maybe.withDefault 0 (List.minimum (List.filterMap width suggestion.lines))

        bare text =
            String.dropLeft (min margin (String.length text - String.length (String.trimLeft text))) text

        settled gone came done =
            if List.length gone == List.length came then
                let
                    pairs =
                        List.map2 (\( old, a ) ( new, b ) -> ( ( old, a, differing old new ), ( new, b ) )) gone came
                in
                List.map (\( ( _, _, parts ), ( text, number ) ) -> { line = Added text, number = number, marks = parts.new }) pairs
                    ++ List.map (\( ( text, number, parts ), _ ) -> { line = Removed text, number = number, marks = parts.old }) pairs
                    ++ done

            else
                List.map (\( text, number ) -> { line = Added text, number = number, marks = [] }) came
                    ++ List.map (\( text, number ) -> { line = Removed text, number = number, marks = [] }) gone
                    ++ done

        next =
            Maybe.map ((+) 1)

        walk left old new gone came done =
            case ( left, came ) of
                ( (Removed text) :: rest, [] ) ->
                    walk rest (next old) new (( bare text, old ) :: gone) [] done

                ( (Removed text) :: rest, _ ) ->
                    walk rest (next old) new [ ( bare text, old ) ] [] (settled gone came done)

                ( (Added text) :: rest, _ ) ->
                    walk rest old (next new) gone (( bare text, new ) :: came) done

                ( (Kept text) :: rest, _ ) ->
                    walk rest (next old) (next new) [] [] ({ line = Kept (bare text), number = new, marks = [] } :: settled gone came done)

                ( (Skipped at) :: rest, _ ) ->
                    walk rest (Maybe.map .old at) (Maybe.map .new at) [] [] ({ line = Skipped at, number = Nothing, marks = [] } :: settled gone came done)

                ( [], _ ) ->
                    List.reverse (settled gone came done)
    in
    walk suggestion.lines suggestion.at suggestion.at [] [] []


fenced : String -> String -> String
fenced info body =
    let
        fence ticks =
            if String.contains ticks body then
                fence (ticks ++ "`")

            else
                ticks
    in
    fence "```" ++ info ++ "\n" ++ body ++ "\n" ++ fence "```"


same : String
same =
    "Fix the same in "


sameIn : Elsewhere -> String
sameIn elsewhere =
    let
        at =
            Place.view elsewhere.place
    in
    same ++ at.path ++ ":" ++ String.fromInt at.line ++ ":\n\n" ++ fenced "" (elsewhere.words ++ "\n" ++ elsewhere.code)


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

                Skipped (Just at) ->
                    "@@ -" ++ String.fromInt at.old ++ " +" ++ String.fromInt at.new ++ " @@"

                Skipped Nothing ->
                    "@@"

        body =
            String.join "\n" (List.map written suggestion.lines)

        ordered place =
            opening ++ place ++ ":\n\n" ++ fenced "diff" body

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

        closed rest =
            let
                ticks =
                    String.left (String.length rest - String.length (trimmed rest)) rest

                trimmed left =
                    Maybe.withDefault left (Maybe.map trimmed (after "`" left))
            in
            case String.split ticks (trimmed rest) of
                [ _, "" ] ->
                    Just ()

                _ ->
                    Nothing

        headed start said =
            case Maybe.map (String.split ":\n\n```") (after start words) of
                Just (place :: body) ->
                    if String.contains "\n" place then
                        Nothing

                    else
                        Maybe.andThen (\_ -> said place) (closed ("```" ++ String.join ":\n\n```" body))

                _ ->
                    Nothing

        named place =
            if place == "" then
                Just "Apply the suggested change"

            else
                Maybe.map (\path -> "Apply the change to " ++ path) (after " to " place)
    in
    case headed opening named of
        Just said ->
            Just said

        Nothing ->
            headed same (\place -> Just (same ++ place))
