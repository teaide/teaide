module GrafanaApp exposing (main)

{-| Grafana: what the app brings and how to start; agents in any chat use its tools.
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
    Widget.panel "Grafana"
        [ Widget.markdown "Dashboards, Prometheus and Loki queries, alerts and incidents from your own Grafana, as you. Built on Grafana's official MCP server (mcp-grafana, Apache-2.0), which runs on this machine."
        , Widget.markdown "Give it two things once in Integrations: GRAFANA_URL, your Grafana's address, and GRAFANA_SERVICE_ACCOUNT_TOKEN, a service account token you create in Grafana. Both are kept in this app's own folder on this machine."
        , Widget.markdown "Then ask in any chat, for example: *show the p95 latency panel from the API dashboard for the last hour* Agents' changes through it still ask you."
        ]
