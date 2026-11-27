module IdeStart exposing (main)

{-| The Classic IDE's start surface, chat only: the start prompt alone in the centre (a goal for the agents in a project; a project to open, clone or connect to with none open). Edit it like any widget: put a line above the prompt, or `Widget.projects` or `Widget.setup` under it, as IdeProjects and IdeSetup do.
-}

import Live
import Widget


main : Live.Program () () (Widget.Widget ())
main =
    Live.program
        { init = ( (), Cmd.none )
        , update = \_ model -> ( model, Cmd.none )
        , view = \_ -> Widget.prompt "Describe the change you want"
        , subscriptions = \_ -> Sub.none
        }
