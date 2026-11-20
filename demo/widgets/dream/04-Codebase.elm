module Codebase exposing (main)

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
    Widget.screen "Codebase"
        (Widget.page
            { title = "Codebase"
            , subtitle = "Modules with their public interface and who uses them, where a definition is used, the types around an expression, and how fast ocamllsp answers."
            , actions = []
            , body =
                Widget.grid
                    [ ( 16, Widget.embed "Modules" )
                    , ( 8, Widget.embed "TypeUsage" )
                    , ( 8, Widget.embed "Types" )
                    , ( 16, Widget.embed "LspLatency" )
                    ]
            }
        )
