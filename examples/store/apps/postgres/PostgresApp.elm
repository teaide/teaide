module PostgresApp exposing (main)

{-| Postgres: what the app brings and how to start; agents in any chat use its tools.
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
    Widget.panel "Postgres"
        [ Widget.markdown "Query your Postgres database, list its tables and explain slow queries. Built on Google's MCP Toolbox for Databases (@toolbox-sdk/server, Apache-2.0) with its Postgres tools, which runs on this machine."
        , Widget.markdown "Give it your database once in Integrations: POSTGRES_HOST, POSTGRES_PORT, POSTGRES_DATABASE, POSTGRES_USER and POSTGRES_PASSWORD, kept in this app's own folder on this machine. Use a read-only role unless you want agents to change data; their changing calls still ask you."
        , Widget.markdown "Then ask in any chat, for example: *which tables have the most rows?* Agents' changes through it still ask you."
        ]
