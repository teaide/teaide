module Counter exposing (main)

import Live
import Widget exposing (Widget)


type Msg
    = Pressed


main =
    Live.program
        { init = ( 0, Cmd.none )
        , update = \Pressed count -> ( count + 1, Cmd.none )
        , view = view
        , subscriptions = \_ -> Sub.none
        }


view : Int -> Widget Msg
view count =
    Widget.line [ Widget.button "Счётчик +1" Pressed, Widget.text ("счёт: " ++ String.fromInt count) ]
