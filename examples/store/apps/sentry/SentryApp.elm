module SentryApp exposing (main)

{-| Sentry: errors as they happen, with the stack, and an agent to fix them. Its page, connecting and first screen are the Store's; agents in any chat use its tools.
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
    Widget.panel "Sentry"
        [ Widget.markdown "Errors as they happen, with the stack, and an agent to fix them."
        , Widget.markdown "Ask about it in any chat. Agents' changes through it still ask you."
        ]
