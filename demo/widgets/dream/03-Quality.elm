module Quality exposing (main)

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
    Widget.screen "Quality"
        (Widget.page
            { title = "Quality"
            , subtitle = "The tests and the build watch side by side, where the code keeps changing, and what the dependencies' licences allow."
            , actions = []
            , body =
                Widget.grid
                    [ ( 8, Widget.embed "TestRunner" )
                    , ( 8, Widget.embed "Build" )
                    , ( 16, Widget.embed "Churn" )
                    , ( 8, Widget.embed "Licences" )
                    , ( 8, Widget.embed "Toolchain" )
                    ]
            }
        )
