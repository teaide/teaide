module NetlifyApp exposing (main)

{-| Netlify: what the app brings and how to start; agents in any chat use its tools.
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
        [ Widget.markdown "Your Netlify sites, deploys, environment variables and forms, as you. Built on Netlify's official MCP server at mcp.netlify.com."
        , Widget.markdown "Sign in once: open Integrations, find Netlify and press Connect. You sign in on netlify.com as yourself; the tokens stay in this app's own folder on this machine."
        , Widget.markdown "Then ask in any chat, for example: *did the last deploy of the docs site succeed?* Agents' changes through it still ask you."
        ]
