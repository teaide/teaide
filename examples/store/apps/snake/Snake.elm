module Snake exposing (main)

{-| Snake: each arrow key or swipe moves the snake one square; eat the apple to grow, and do not bite yourself.
-}

import Canvas
import Live
import Widget exposing (Widget)


type Direction
    = Left
    | Right
    | Up
    | Down


type Game
    = Playing
    | Bitten


type alias Model =
    { body : List ( Int, Int ), eaten : Int, game : Game }


type Msg
    = Move Direction
    | Again


main : Live.Program Model Msg (Widget Msg)
main =
    Live.program
        { init = ( fresh, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


fresh : Model
fresh =
    { body = [ ( 2, 4 ), ( 1, 4 ), ( 0, 4 ) ], eaten = 0, game = Playing }


side : Int
side =
    10


apples : List ( Int, Int )
apples =
    [ ( 5, 4 ), ( 7, 1 ), ( 2, 8 ), ( 8, 7 ), ( 4, 2 ), ( 1, 1 ), ( 9, 5 ) ]


apple : Int -> ( Int, Int )
apple eaten =
    Maybe.withDefault ( 0, 0 ) (List.head (List.drop (modBy (List.length apples) eaten) apples))


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case ( msg, model.game ) of
        ( Again, _ ) ->
            ( fresh, Cmd.none )

        ( Move _, Bitten ) ->
            ( model, Cmd.none )

        ( Move direction, Playing ) ->
            let
                ( x, y ) =
                    Maybe.withDefault ( 0, 0 ) (List.head model.body)

                head =
                    case direction of
                        Left ->
                            ( modBy side (x - 1), y )

                        Right ->
                            ( modBy side (x + 1), y )

                        Up ->
                            ( x, modBy side (y - 1) )

                        Down ->
                            ( x, modBy side (y + 1) )
            in
            if head == apple model.eaten then
                ( { model | body = head :: model.body, eaten = model.eaten + 1 }, Cmd.none )

            else if List.member head (List.take (List.length model.body - 1) model.body) then
                ( { model | game = Bitten }, Cmd.none )

            else
                ( { model | body = head :: List.take (List.length model.body - 1) model.body }, Cmd.none )


view : Model -> Widget Msg
view model =
    Widget.keys
        [ ( "ArrowLeft", Move Left ), ( "ArrowRight", Move Right ), ( "ArrowUp", Move Up ), ( "ArrowDown", Move Down ) ]
        (Widget.column
            [ Widget.heading
                (case model.game of
                    Playing ->
                        "Length " ++ String.fromInt (List.length model.body)

                    Bitten ->
                        "Bitten at length " ++ String.fromInt (List.length model.body)
                )
            , Widget.drawing (Canvas.draw { width = 320, height = 320 } (board model))
            , case model.game of
                Playing ->
                    Widget.muted "Arrow keys or swipe: one square a press."

                Bitten ->
                    Widget.button "Play again" Again
            ]
        )


board : Model -> List Canvas.Shape
board model =
    let
        cell =
            32

        square inset ( x, y ) color =
            Canvas.Path
                { segments =
                    [ Canvas.MoveTo (toFloat (x * cell) + inset) (toFloat (y * cell) + inset)
                    , Canvas.LineTo (toFloat (x * cell + cell) - inset) (toFloat (y * cell) + inset)
                    , Canvas.LineTo (toFloat (x * cell + cell) - inset) (toFloat (y * cell + cell) - inset)
                    , Canvas.LineTo (toFloat (x * cell) + inset) (toFloat (y * cell + cell) - inset)
                    , Canvas.Close
                    ]
                , fill = Just color
                , stroke = Nothing
                }

        ( appleX, appleY ) =
            apple model.eaten
    in
    List.concatMap (\y -> List.map (\x -> square 1 ( x, y ) { red = 0.22, green = 0.22, blue = 0.24, alpha = 1 }) (List.range 0 (side - 1))) (List.range 0 (side - 1))
        ++ [ Canvas.Path
                { segments = [ Canvas.Arc { x = toFloat (appleX * cell + cell // 2), y = toFloat (appleY * cell + cell // 2), radius = 11, from = 0, to = 6.2832 } ]
                , fill = Just { red = 0.98, green = 0.3, blue = 0.34, alpha = 1 }
                , stroke = Nothing
                }
           ]
        ++ List.indexedMap
            (\index part ->
                square 3
                    part
                    (if index == 0 then
                        { red = 0.26, green = 0.75, blue = 0.4, alpha = 1 }

                     else
                        { red = 0.14, green = 0.58, blue = 0.3, alpha = 1 }
                    )
            )
            model.body
