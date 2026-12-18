module SupabaseApp exposing (main)

{-| Supabase: what the app brings and how to start; agents in any chat use its tools.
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
    Widget.panel "Supabase"
        [ Widget.markdown "Your Supabase projects: tables, SQL, migrations, logs, edge functions and branches, as you. Built on Supabase's official MCP server at mcp.supabase.com."
        , Widget.markdown "Sign in once: open Integrations, find Supabase and press Connect. You sign in on supabase.com as yourself; the tokens stay in this app's own folder on this machine."
        , Widget.markdown "Then ask in any chat, for example: *show the schema of the profiles table* Agents' changes through it still ask you."
        ]
