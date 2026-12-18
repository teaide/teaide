module LinearApp exposing (main)

{-| Linear: what the app brings and how to start; agents in any chat use its tools.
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
    Widget.panel "Linear"
        [ Widget.markdown "Find, create and update Linear issues, projects and comments, as you. Built on Linear's official MCP server at mcp.linear.app."
        , Widget.markdown "Sign in once: open Integrations, find Linear and press Connect. You sign in on linear.app as yourself; the tokens stay in this app's own folder on this machine."
        , Widget.markdown "Then ask in any chat, for example: *what is assigned to me this cycle?* Agents' changes through it still ask you."
        ]
