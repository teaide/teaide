module FolderFacts exposing (Share, ago, asked, expanded, folderOf, leaf, matching, shares, shown, size)

{-| The Open a folder sheet's pure readings of paths, names, times, sizes and shares; the core's property tests interpret it.
-}


import Asked exposing (Asked(..), Wish(..))


type alias Share =
    { name : String, share : Int }


asked : String -> Maybe String
asked words =
    case Asked.read words of
        FolderPath path ->
            case Asked.read (String.replace path "" words) of
                Words ToOpen "" ->
                    Just path

                Words Unsaid "" ->
                    Just path

                _ ->
                    Nothing

        _ ->
            Nothing


shown : String -> String -> String
shown home path =
    if not (String.isEmpty home) && (path == home || String.startsWith (home ++ "/") path) then
        "~" ++ String.dropLeft (String.length home) path

    else
        path


expanded : String -> String -> String
expanded home path =
    if path == "~" || String.startsWith "~/" path then
        home ++ String.dropLeft 1 path

    else
        path


folderOf : String -> String
folderOf path =
    if String.endsWith "/" path then
        path

    else
        String.join "/" (List.reverse (List.drop 1 (List.reverse (String.split "/" path)))) ++ "/"


leaf : String -> String
leaf path =
    Maybe.withDefault "" (List.head (List.reverse (String.split "/" path)))


matching : String -> List { a | name : String } -> List { a | name : String }
matching typed folders =
    let
        wanted =
            String.toLower (leaf typed)

        started =
            List.filter (\folder -> String.startsWith wanted (String.toLower folder.name)) folders
    in
    List.filter (\folder -> folder.name == leaf typed) started ++ List.filter (\folder -> folder.name /= leaf typed) started


ago : Float -> Float -> String
ago now time =
    let
        days =
            floor ((now - time) / 86400)
    in
    if days < 1 then
        "today"

    else if days < 2 then
        "yesterday"

    else if days < 7 then
        String.fromInt days ++ " days ago"

    else if days < 14 then
        "last week"

    else if days < 30 then
        String.fromInt (days // 7) ++ " weeks ago"

    else if days < 60 then
        "last month"

    else if days < 365 then
        String.fromInt (days // 30) ++ " months ago"

    else if days < 730 then
        "last year"

    else
        String.fromInt (days // 365) ++ " years ago"


size : Int -> String
size bytes =
    let
        tenths value unit =
            let
                scaled =
                    round (toFloat bytes * 10 / value)
            in
            String.fromInt (scaled // 10) ++ "." ++ String.fromInt (modBy 10 scaled) ++ " " ++ unit
    in
    if bytes < 1000 then
        String.fromInt bytes ++ " B"

    else if bytes < 1000000 then
        tenths 1000 "KB"

    else if bytes < 1000000000 then
        tenths 1000000 "MB"

    else
        tenths 1000000000 "GB"


shares : List ( String, Int ) -> List Share
shares written =
    let
        total =
            List.sum (List.map (\( _, bytes ) -> max 0 bytes) written)

        floors =
            List.map (\( name, bytes ) -> ( name, (max 0 bytes * 100) // max 1 total, modBy (max 1 total) (max 0 bytes * 100) )) written

        left =
            if total == 0 then
                0

            else
                100 - List.sum (List.map (\( _, whole, _ ) -> whole) floors)

        lifted =
            List.take left (List.map Tuple.first (List.sortBy (\( _, rest ) -> negate rest) (List.indexedMap (\at ( _, _, rest ) -> ( at, rest )) floors)))
    in
    List.indexedMap
        (\at ( name, whole, _ ) ->
            { name = name
            , share =
                if List.member at lifted then
                    whole + 1

                else
                    whole
            }
        )
        floors
