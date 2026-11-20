module Web exposing (main)

import Live
import Widget


main : Live.Program () Never (Widget.Widget Never)
main =
    Live.program
        { init = ( (), Cmd.none )
        , update = \message _ -> never message
        , view = view
        , subscriptions = \_ -> Sub.none
        }


view : () -> Widget.Widget Never
view _ =
    Widget.screen "HTTP"
        (Widget.page
            { title = "HTTP"
            , subtitle = "Dream's routes, an example app to send requests to, what it logged, and which routes no test reaches."
            , actions = []
            , body =
                Widget.grid
                    [ ( 6, Widget.embed "Routes" )
                    , ( 10, Widget.embed "Playground" )
                    , ( 8, Widget.embed "Requests" )
                    , ( 8, Widget.embed "RouteTests" )
                    ]
            }
        )
