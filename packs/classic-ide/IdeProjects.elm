module IdeProjects exposing (main)

{-| The Classic IDE's start surface with the recent projects: the start prompt, and under it this machine's projects by last activity, each with its branch, its agents at work and what waits there.
-}

import Live
import Widget


main : Live.Program () () (Widget.Widget ())
main =
    Live.program
        { init = ( (), Cmd.none )
        , update = \_ model -> ( model, Cmd.none )
        , view = \_ -> Widget.column [ Widget.prompt "Describe the change you want", Widget.projects ]
        , subscriptions = \_ -> Sub.none
        }
