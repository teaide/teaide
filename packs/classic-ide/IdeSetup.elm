module IdeSetup exposing (main)

{-| The Classic IDE's start surface with the setup: the start prompt, and under it what stands before the first goal (the repository, the model, the goals the repository suggests), or with no project open the ways to start and the machines.
-}

import Live
import Widget


main : Live.Program () () (Widget.Widget ())
main =
    Live.program
        { init = ( (), Cmd.none )
        , update = \_ model -> ( model, Cmd.none )
        , view = \_ -> Widget.column [ Widget.prompt "Describe the change you want", Widget.setup ]
        , subscriptions = \_ -> Sub.none
        }
