module Unified exposing (Counts, Hunk, Line(..), counts, hunks)

{-| A file's change as a unified diff: Myers' line diff of the text before and after, grouped into hunks with three lines of context, in the text form `Patch.view` draws.
-}

import Array exposing (Array)
import Dict exposing (Dict)
import Set


{-| One line of the change: kept on both sides, gone from the old file, or new in the new file.
-}
type Line
    = Same Int Int String
    | Gone Int String
    | Came Int String


{-| A hunk of the change: where it starts in the old and the new file, how many lines it spans in each, and its lines with three lines of context around the changed ones.
-}
type alias Hunk =
    { old : Int, oldCount : Int, new : Int, newCount : Int, lines : List Line }


{-| How many lines a change adds and removes.
-}
type alias Counts =
    { added : Int, removed : Int }


counts : String -> String -> Counts
counts before after =
    List.foldl
        (\line tally ->
            case line of
                Same _ _ _ ->
                    tally

                Gone _ _ ->
                    { tally | removed = tally.removed + 1 }

                Came _ _ ->
                    { tally | added = tally.added + 1 }
        )
        { added = 0, removed = 0 }
        (lines before after)


hunks : String -> String -> List Hunk
hunks before after =
    let
        all =
            Array.fromList (lines before after)

        size =
            Array.length all

        spans =
            List.foldl
                (\( index, line ) found ->
                    case ( line, found ) of
                        ( Same _ _ _, _ ) ->
                            found

                        ( _, ( first, last ) :: rest ) ->
                            if index - 3 <= last + 1 then
                                ( first, min (size - 1) (index + 3) ) :: rest

                            else
                                ( max 0 (index - 3), min (size - 1) (index + 3) ) :: found

                        ( _, [] ) ->
                            [ ( max 0 (index - 3), min (size - 1) (index + 3) ) ]
                )
                []
                (Array.toIndexedList all)
                |> List.reverse

        hunk ( first, last ) =
            let
                part =
                    List.filterMap (\index -> Array.get index all) (List.range first last)

                old =
                    List.filterMap
                        (\line ->
                            case line of
                                Same at _ _ ->
                                    Just at

                                Gone at _ ->
                                    Just at

                                Came _ _ ->
                                    Nothing
                        )
                        part

                new =
                    List.filterMap
                        (\line ->
                            case line of
                                Same _ at _ ->
                                    Just at

                                Came at _ ->
                                    Just at

                                Gone _ _ ->
                                    Nothing
                        )
                        part
            in
            { old = Maybe.withDefault 0 (List.head old), oldCount = List.length old, new = Maybe.withDefault 0 (List.head new), newCount = List.length new, lines = part }
    in
    List.map hunk spans


lines : String -> String -> List Line
lines before after =
    let
        split contents =
            if String.isEmpty contents then
                []

            else if String.endsWith "\n" contents then
                String.lines (String.dropRight 1 contents)

            else
                String.lines contents

        common same left right =
            case ( left, right ) of
                ( old :: restOld, fresh :: restNew ) ->
                    if old == fresh then
                        common (old :: same) restOld restNew

                    else
                        ( same, left, right )

                _ ->
                    ( same, left, right )

        ( headReversed, oldRest, newRest ) =
            common [] (split before) (split after)

        ( tail, oldReversed, newReversed ) =
            common [] (List.reverse oldRest) (List.reverse newRest)

        skipped =
            List.length headReversed

        olds =
            List.reverse oldReversed

        news =
            List.reverse newReversed

        shared others own =
            let
                known =
                    Set.fromList others
            in
            Array.fromList (List.filter (\( _, line ) -> Set.member line known) (List.indexedMap Tuple.pair own))

        a =
            shared news olds

        b =
            shared olds news

        n =
            Array.length a

        m =
            Array.length b

        at k v =
            Maybe.withDefault 0 (Dict.get k v)

        snake x y =
            if x < n && y < m && Maybe.map Tuple.second (Array.get x a) == Maybe.map Tuple.second (Array.get y b) then
                snake (x + 1) (y + 1)

            else
                x

        downward d k v =
            k == -d || (k /= d && at (k - 1) v < at (k + 1) v)

        search d v trace =
            let
                visit k ( known, reached ) =
                    case reached of
                        Reached ->
                            ( known, reached )

                        Searching ->
                            let
                                start =
                                    if downward d k known then
                                        at (k + 1) known

                                    else
                                        at (k - 1) known + 1

                                x =
                                    snake start (start - k)
                            in
                            ( Dict.insert k x known
                            , if x >= n && x - k >= m then
                                Reached

                              else
                                Searching
                            )

                ( after_, outcome ) =
                    List.foldl visit ( v, Searching ) (List.map (\i -> 2 * i - d) (List.range 0 d))
            in
            case outcome of
                Reached ->
                    Just (v :: trace)

                Searching ->
                    if d >= 1500 then
                        Nothing

                    else
                        search (d + 1) after_ (v :: trace)

        back trace x y acc =
            case trace of
                [] ->
                    acc

                v :: rest ->
                    let
                        d =
                            List.length rest

                        k =
                            x - y

                        previous =
                            if downward d k v then
                                k + 1

                            else
                                k - 1

                        fromX =
                            at previous v

                        fromY =
                            fromX - previous

                        diagonal cx cy kept =
                            if cx > fromX && cy > fromY then
                                diagonal (cx - 1) (cy - 1) (( cx - 1, cy - 1 ) :: kept)

                            else
                                kept
                    in
                    back rest fromX fromY (diagonal x y acc)

        pairs =
            if n == 0 || m == 0 then
                []

            else
                Maybe.withDefault [] (Maybe.map (\trace -> back trace n m []) (search 0 (Dict.singleton 1 0) []))

        met =
            List.filterMap (\( x, y ) -> Maybe.map2 (\( old, _ ) ( new, _ ) -> ( old, new )) (Array.get x a) (Array.get y b)) pairs

        apart make from =
            List.indexedMap (\index line -> make (skipped + from + index + 1) line)

        walked ( old, new ) ( ( oldAt, newAt ), ( oldLeft, newLeft ), found ) =
            let
                kept =
                    List.map (Same (skipped + old + 1) (skipped + new + 1)) (List.take 1 (List.drop (old - oldAt) oldLeft))
            in
            ( ( old + 1, new + 1 )
            , ( List.drop (old - oldAt + 1) oldLeft, List.drop (new - newAt + 1) newLeft )
            , kept :: apart Came newAt (List.take (new - newAt) newLeft) :: apart Gone oldAt (List.take (old - oldAt) oldLeft) :: found
            )

        ( ( lastOld, lastNew ), ( restOlds, restNews ), walk ) =
            List.foldl walked ( ( 0, 0 ), ( olds, news ), [] ) met
    in
    List.concat
        [ List.indexedMap (\index line -> Same (index + 1) (index + 1) line) (List.reverse headReversed)
        , List.concat (List.reverse walk)
        , apart Gone lastOld restOlds
        , apart Came lastNew restNews
        , List.indexedMap (\index line -> Same (skipped + List.length olds + index + 1) (skipped + List.length news + index + 1) line) tail
        ]


{-| Whether the search for the shortest edit reached both ends yet.
-}
type Search
    = Searching
    | Reached
