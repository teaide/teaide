module Place exposing (Path, Place, file, inside, linked, mentioned, spoken, view)

{-| A place in the project an agent's words name: a file inside the checkout, and a line of it. A path that leaves the checkout is never one.
-}


{-| A file's path from the checkout's root.
-}
type Path
    = Path String


{-| A file inside the checkout and a line of it, from 1.
-}
type Place
    = Place Path Int


inside : Maybe String -> String -> Maybe Path
inside root written =
    let
        without prefix text =
            if String.startsWith prefix text then
                String.dropLeft (String.length prefix) text

            else
                text

        relative =
            without "./" (Maybe.withDefault written (Maybe.map (\folder -> without (folder ++ "/") written) root))

        plain c =
            Char.toCode c > 32 && Char.toCode c /= 127 && not (String.contains (String.fromChar c) ":\\%?#\"<>|*`")

        named segment =
            segment /= "" && segment /= "." && segment /= ".."
    in
    if List.all named (String.split "/" relative) && String.all plain relative && not (String.startsWith "~" relative) then
        Just (Path relative)

    else
        Nothing


spoken : Path -> String
spoken (Path path) =
    path


file : Place -> ( Path, Int )
file (Place path line) =
    ( path, line )


view : Place -> { path : String, line : Int }
view (Place path line) =
    { path = spoken path, line = line }


mentioned : Maybe String -> String -> Maybe Place
mentioned root written =
    let
        numbers text =
            List.foldr (Maybe.map2 (::)) (Just []) (List.map counted (String.split "-" text))

        counted digits =
            if digits /= "" && String.all Char.isDigit digits then
                Maybe.andThen
                    (\line ->
                        if line > 0 then
                            Just line

                        else
                            Nothing
                    )
                    (String.toInt digits)

            else
                Nothing

        placed path line =
            if String.contains "/" path then
                Maybe.map2 Place (inside root path) (Maybe.andThen List.head (numbers line))

            else
                Nothing
    in
    case String.split ":" written of
        [ path, line ] ->
            placed path line

        [ path, line, column ] ->
            Maybe.andThen (\_ -> placed path line) (counted column)

        _ ->
            Nothing


linked : Maybe String -> String -> Maybe Place
linked root written =
    let
        rooted =
            if String.contains "/" written then
                written

            else
                "./" ++ written

        lined =
            case String.split "#L" rooted of
                [ path, lines ] ->
                    path ++ ":" ++ String.replace "L" "" lines

                _ ->
                    rooted
    in
    case mentioned root lined of
        Just place ->
            Just place

        Nothing ->
            Maybe.map (\path -> Place path 1) (inside root lined)
