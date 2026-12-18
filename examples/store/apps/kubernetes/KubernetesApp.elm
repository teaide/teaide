module KubernetesApp exposing (main)

{-| Kubernetes: your clusters’ pods, logs and events, and an agent to read them. Its page, connecting and first screen are the Store's; agents in any chat use its tools.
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
    Widget.panel "Kubernetes"
        [ Widget.markdown "Your clusters’ pods, logs and events, and an agent to read them."
        , Widget.markdown "Ask about it in any chat. Agents' changes through it still ask you."
        ]
