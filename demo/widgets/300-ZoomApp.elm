module ZoomApp exposing (main)

import Live
import Widget


main : Live.Program () () (Widget.Widget ())
main =
    Live.program
        { init = ( (), Cmd.none )
        , update = \_ model -> ( model, Cmd.none )
        , view =
            \_ ->
                Widget.screen "Zoom"
                    (Widget.page
                        { title = "Zoom"
                        , subtitle = "Meetings, recordings and their summaries"
                        , actions = []
                        , body = Widget.tabs [ ( "Meetings", Widget.embed "ZoomMeetings" ), ( "Recordings", Widget.embed "ZoomRecordings" ) ]
                        }
                    )
        , subscriptions = \_ -> Sub.none
        }
