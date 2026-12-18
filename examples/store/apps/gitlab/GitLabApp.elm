module GitLabApp exposing (main)

{-| GitLab: merge requests, pipelines and issues on gitlab.com, without leaving TeaIDE. Its page, connecting and first screen are the Store's; agents in any chat use its tools.
-}

import Live
import Widget exposing (Widget)


main : Live.Program () () (Widget ())
main =
    Live.program
        { init = ( (), Cmd.none )
        , update = \_ model -> ( model, Cmd.none )
        , view = \_ -> view
        , subscriptions = \_ -> Sub.none
        }


view : Widget ()
view =
    Widget.panel "GitLab"
        [ Widget.markdown "Merge requests, pipelines and issues on gitlab.com, without leaving TeaIDE."
        , Widget.markdown "Ask about it in any chat. Agents' changes through it still ask you."
        ]
