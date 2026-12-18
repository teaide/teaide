module SentryApp exposing (main)

{-| Sentry: what the app brings and how to start; agents in any chat use its tools.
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
        [ Widget.markdown "Errors, issues, events and releases from your Sentry organisations, with stack traces next to your code, as you. Built on Sentry's official MCP server at mcp.sentry.dev."
        , Widget.markdown "Sign in once: open Integrations, find Sentry and press Connect. You sign in on sentry.io as yourself; the tokens stay in this app's own folder on this machine."
        , Widget.markdown "Then ask in any chat, for example: *what are the newest unresolved errors in the web project?* Agents' changes through it still ask you."
        ]
