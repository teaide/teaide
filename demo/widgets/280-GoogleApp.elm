module GoogleApp exposing (main)

import Live
import Widget


main : Live.Program () () (Widget.Widget ())
main =
    Live.program
        { init = ( (), Cmd.none )
        , update = \_ model -> ( model, Cmd.none )
        , view =
            \_ ->
                Widget.screen "Google"
                    (Widget.page
                        { title = "Google Workspace"
                        , subtitle = "Drive, Gmail and Calendar"
                        , actions = []
                        , body =
                            Widget.tabs
                                [ ( "Drive", Widget.embed "GoogleDrive" )
                                , ( "Gmail", Widget.embed "GmailInbox" )
                                , ( "Calendar", Widget.embed "GoogleCalendar" )
                                ]
                        }
                    )
        , subscriptions = \_ -> Sub.none
        }
