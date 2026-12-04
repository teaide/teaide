module Catch exposing (main)

{-| Catch: move the square onto the star with the arrow keys, or swipe on a phone; each star caught scores one.
-}

import Canvas
import Live
import Widget exposing (Widget)


type Direction
    = Left
    | Right
    | Up
    | Down


type alias Model =
    { player : ( Int, Int ), caught : Int }


type Msg
    = Move Direction


main : Live.Program Model Msg (Widget Msg)
main =
    Live.program
        { init = ( { player = ( 0, 0 ), caught = 0 }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


side : Int
side =
    8


stars : List ( Int, Int )
stars =
    [ ( 2, 0 ), ( 5, 3 ), ( 1, 6 ), ( 7, 7 ), ( 3, 4 ) ]


star : Int -> ( Int, Int )
star caught =
    Maybe.withDefault ( 0, 0 ) (List.head (List.drop (modBy (List.length stars) caught) stars))


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Move direction ->
            let
                ( x, y ) =
                    model.player

                moved =
                    case direction of
                        Left ->
                            ( max 0 (x - 1), y )

                        Right ->
                            ( min (side - 1) (x + 1), y )

                        Up ->
                            ( x, max 0 (y - 1) )

                        Down ->
                            ( x, min (side - 1) (y + 1) )
            in
            if moved == star model.caught then
                ( { player = moved, caught = model.caught + 1 }, Cmd.none )

            else
                ( { model | player = moved }, Cmd.none )


view : Model -> Widget Msg
view model =
    Widget.keys
        [ ( "ArrowLeft", Move Left ), ( "ArrowRight", Move Right ), ( "ArrowUp", Move Up ), ( "ArrowDown", Move Down ) ]
        (Widget.column
            [ Widget.heading ("Caught " ++ String.fromInt model.caught)
            , Widget.drawing (Canvas.draw { width = 256, height = 256 } (board model))
            , Widget.muted "Arrow keys or swipe."
            ]
        )


board : Model -> List Canvas.Shape
board model =
    let
        cell =
            32

        square ( x, y ) color =
            Canvas.Path
                { segments =
                    [ Canvas.MoveTo (toFloat (x * cell) + 4) (toFloat (y * cell) + 4)
                    , Canvas.LineTo (toFloat (x * cell + cell) - 4) (toFloat (y * cell) + 4)
                    , Canvas.LineTo (toFloat (x * cell + cell) - 4) (toFloat (y * cell + cell) - 4)
                    , Canvas.LineTo (toFloat (x * cell) + 4) (toFloat (y * cell + cell) - 4)
                    , Canvas.Close
                    ]
                , fill = Just color
                , stroke = Nothing
                }

        ( starX, starY ) =
            star model.caught
    in
    List.concatMap (\y -> List.map (\x -> square ( x, y ) { red = 0.94, green = 0.94, blue = 0.94, alpha = 1 }) (List.range 0 (side - 1))) (List.range 0 (side - 1))
        ++ [ Canvas.Path
                { segments = [ Canvas.Arc { x = toFloat (starX * cell + cell // 2), y = toFloat (starY * cell + cell // 2), radius = 10, from = 0, to = 6.2832 } ]
                , fill = Just { red = 0.95, green = 0.76, blue = 0.07, alpha = 1 }
                , stroke = Nothing
                }
           , square model.player { red = 0.06, green = 0.38, blue = 0.99, alpha = 1 }
           ]
