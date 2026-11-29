module Game2048 exposing (main)

import Live
import Widget


type Direction
    = Left
    | Right
    | Up
    | Down


type Msg
    = Slid Direction
    | Restarted


start : List (List Int)
start =
    [ [ 2, 0, 0, 2 ], [ 0, 4, 0, 0 ], [ 0, 0, 2, 0 ], [ 0, 0, 0, 0 ] ]


merged : List Int -> List Int
merged row =
    let
        joined cells =
            case cells of
                a :: b :: rest ->
                    if a == b then
                        (a + b) :: joined rest

                    else
                        a :: joined (b :: rest)

                _ ->
                    cells

        out =
            joined (List.filter (\n -> n /= 0) row)
    in
    out ++ List.repeat (4 - List.length out) 0


turned : List (List Int) -> List (List Int)
turned rows =
    List.map (\i -> List.filterMap (\row -> List.head (List.drop i row)) rows) (List.range 0 3)


slid : Direction -> List (List Int) -> List (List Int)
slid direction rows =
    case direction of
        Left ->
            List.map merged rows

        Right ->
            List.map (\row -> List.reverse (merged (List.reverse row))) rows

        Up ->
            turned (List.map merged (turned rows))

        Down ->
            turned (List.map (\row -> List.reverse (merged (List.reverse row))) (turned rows))


seeded : List (List Int) -> List (List Int)
seeded rows =
    let
        cells =
            List.concat rows

        free =
            List.head (List.filter (\( _, n ) -> n == 0) (List.indexedMap Tuple.pair cells))
    in
    case free of
        Just ( at, _ ) ->
            List.map (\r -> List.map (\c -> if r * 4 + c == at then 2 else Maybe.withDefault 0 (List.head (List.drop (r * 4 + c) cells))) (List.range 0 3)) (List.range 0 3)

        Nothing ->
            rows


score : List (List Int) -> Int
score rows =
    List.sum (List.concat rows)


main : Live.Program (List (List Int)) Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( start, Cmd.none )
        , update =
            \msg rows ->
                case msg of
                    Slid direction ->
                        let
                            next =
                                slid direction rows
                        in
                        ( if next == rows then rows else seeded next, Cmd.none )

                    Restarted ->
                        ( start, Cmd.none )
        , view =
            \rows ->
                Widget.panel "2048"
                    [ Widget.stat "Score" (String.fromInt (score rows))
                    , Widget.table [ "", "", "", "" ] (List.map (List.map (\n -> if n == 0 then Widget.muted "·" else Widget.label (String.fromInt n))) rows)
                    , Widget.line
                        [ Widget.button "Left" (Slid Left)
                        , Widget.button "Up" (Slid Up)
                        , Widget.button "Down" (Slid Down)
                        , Widget.button "Right" (Slid Right)
                        , Widget.button "New game" Restarted
                        ]
                    ]
        , subscriptions = \_ -> Sub.none
        }
