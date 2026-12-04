module Ranking exposing (Tier(..), matched, order)

{-| How well a typed query matches a name: as a whole word, at a word's start, inside a word, or as letters scattered through it, in that order.
-}


{-| How a query was found in a name, best first.
-}
type Tier
    = Word
    | WordStart
    | Substring
    | Scattered


{-| Whether the letter before a scattered match matched too.
-}
type Streak
    = Adjacent
    | Apart


matched : String -> String -> Maybe ( Tier, Int )
matched wanted text =
    let
        query =
            String.toLower (String.trim wanted)

        lowered =
            String.toLower text

        at index =
            String.slice index (index + 1) text

        alphanumeric char =
            String.any Char.isAlphaNum char

        joined previous current =
            alphanumeric previous && alphanumeric current && not (String.any Char.isLower previous && String.any Char.isUpper current)

        startsWord index =
            index == 0 || not (joined (at (index - 1)) (at index))

        endsWord index =
            index + String.length query >= String.length text || not (joined (at (index + String.length query - 1)) (at (index + String.length query)))

        tierAt index =
            case ( startsWord index, endsWord index ) of
                ( True, True ) ->
                    ( Word, negate index )

                ( True, False ) ->
                    ( WordStart, negate index )

                ( False, _ ) ->
                    ( Substring, negate index )

        scattered =
            let
                starts previous current =
                    List.member previous [ '/', '.', '_', '-', ' ', ':', '(' ] || (Char.isLower previous && Char.isUpper current)

                go streak needles previous hay =
                    case ( needles, hay ) of
                        ( [], _ ) ->
                            Just 0

                        ( _, [] ) ->
                            Nothing

                        ( needle :: rest, current :: more ) ->
                            if Char.toLower needle == Char.toLower current then
                                Maybe.map
                                    (\after ->
                                        after
                                            + (case streak of
                                                Adjacent ->
                                                    5

                                                Apart ->
                                                    1
                                              )
                                            + (if starts previous current then
                                                6

                                               else
                                                0
                                              )
                                    )
                                    (go Adjacent rest current more)

                            else
                                Maybe.map (\after -> after - 1) (go Apart needles current more)
            in
            Maybe.map (\points -> ( Scattered, points )) (go Adjacent (String.toList (String.replace " " "" query)) '/' (String.toList text))
    in
    if String.isEmpty query then
        Just ( Word, 0 )

    else
        case List.sortBy (\( tier, points ) -> ( order tier, negate points )) (List.map tierAt (String.indexes query lowered)) of
            best :: _ ->
                Just best

            [] ->
                scattered


order : Tier -> Int
order tier =
    case tier of
        Word ->
            0

        WordStart ->
            1

        Substring ->
            2

        Scattered ->
            3
