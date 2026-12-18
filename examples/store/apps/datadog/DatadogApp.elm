module DatadogApp exposing (main)

{-| Datadog: what the app brings and how to start; agents in any chat use its tools.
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
    Widget.panel "Datadog"
        [ Widget.markdown "Logs, metrics, monitors, traces and incidents from your Datadog organisation on the US1 site, as you. Built on Datadog's official MCP server."
        , Widget.markdown "Sign in once: open Integrations, find Datadog and press Connect. You sign in on datadoghq.com as yourself; the tokens stay in this app's own folder on this machine. Your Datadog admin may have to allow its sign-in address first."
        , Widget.markdown "Then ask in any chat, for example: *which monitors are alerting right now?* Agents' changes through it still ask you."
        ]
