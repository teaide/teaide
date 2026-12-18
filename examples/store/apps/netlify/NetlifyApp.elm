module NetlifyApp exposing (main)

{-| Netlify: your Netlify sites and deploys, and an agent to ship them. Its page, connecting and first screen are the Store's; agents in any chat use its tools.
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
    Widget.panel "Netlify"
        [ Widget.markdown "Your Netlify sites and deploys, and an agent to ship them."
        , Widget.markdown "Ask about it in any chat. Agents' changes through it still ask you."
        ]
