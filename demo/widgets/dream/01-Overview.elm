module Overview exposing (main)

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
    Widget.screen "Overview"
        (Widget.page
            { title = "Overview"
            , subtitle = "Where the project stands: the build, the tests and the language server, where work and risk gather, and what to do next."
            , actions = []
            , body =
                Widget.grid
                    [ ( 16, Widget.embed "Status" )
                    , ( 16, Widget.embed "NextSteps" )
                    , ( 8, Widget.embed "Hotspots" )
                    , ( 8, Widget.embed "Libraries" )
                    , ( 8, Widget.embed "Todos" )
                    , ( 8, Widget.embed "Packages" )
                    ]
            }
        )
