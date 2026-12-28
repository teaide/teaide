module Chart exposing (Chart, Limit, Series, parse)

{-| Values over a shared axis, as a `chart` fence writes them: a header `time, p95, p50`, a row for each point, and `limit SLO 500` for a line not to cross. Rows that do not agree with the header are no chart.
-}


{-| A line of the chart: its name and its points by key, a gap where the row had no value.
-}
type alias Series =
    { name : String, points : List { key : String, value : Float } }


{-| A value the lines are measured against, as it was written.
-}
type alias Limit =
    { name : String, value : Float }


type alias Chart =
    { title : String, note : String, first : Series, others : List Series, limits : List Limit }


parse : String -> List String -> Maybe Chart
parse info lines =
    let
        cells line =
            List.map String.trim (String.split "," line)

        finite written =
            Maybe.andThen
                (\number ->
                    if isNaN number || isInfinite number then
                        Nothing

                    else
                        Just number
                )
                (String.toFloat written)

        limit line =
            case ( String.contains "," line, String.words line ) of
                ( False, "limit" :: rest ) ->
                    case List.reverse rest of
                        written :: (_ :: _ as name) ->
                            Maybe.map (\number -> { name = String.join " " (List.reverse name), value = number }) (finite written)

                        _ ->
                            Nothing

                _ ->
                    Nothing

        whole found =
            List.foldr (Maybe.map2 (::)) (Just []) found

        distinct names =
            case names of
                name :: rest ->
                    name /= "" && not (List.member name rest) && distinct rest

                [] ->
                    True

        value written =
            if written == "" then
                Just Nothing

            else
                Maybe.map Just (finite written)

        row width line =
            case cells line of
                key :: values ->
                    if List.length values == width then
                        Maybe.map (Tuple.pair key) (whole (List.map value values))

                    else
                        Nothing

                [] ->
                    Nothing

        series rows index name =
            { name = name
            , points = List.filterMap (\( key, values ) -> Maybe.andThen (Maybe.map (\found -> { key = key, value = found })) (List.head (List.drop index values))) rows
            }

        ( title, note ) =
            case String.split " · " info of
                named :: rest ->
                    ( String.trim named, String.trim (String.join " · " rest) )

                [] ->
                    ( "", "" )

        ( limits, data ) =
            List.partition (\line -> limit line /= Nothing) (List.filter (String.trim >> (/=) "") lines)
    in
    case List.map cells data of
        (_ :: names) :: _ ->
            Maybe.andThen
                (\rows ->
                    case List.indexedMap (series rows) names of
                        first :: others ->
                            if distinct names && distinct (List.map Tuple.first rows) && List.all (\each -> List.length each.points > 1) (first :: others) then
                                Just { title = title, note = note, first = first, others = others, limits = List.filterMap limit limits }

                            else
                                Nothing

                        [] ->
                            Nothing
                )
                (whole (List.map (row (List.length names)) (List.drop 1 data)))

        _ ->
            Nothing
