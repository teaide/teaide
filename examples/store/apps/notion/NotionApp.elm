module NotionApp exposing (main)

{-| Notion: what the app brings and how to start; agents in any chat use its tools.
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
    Widget.panel "Notion"
        [ Widget.markdown "Search, read and write the Notion pages and databases you can open, as you. Built on Notion's official MCP server at mcp.notion.com."
        , Widget.markdown "Sign in once: open Integrations, find Notion and press Connect. You sign in on notion.so as yourself; the tokens stay in this app's own folder on this machine."
        , Widget.markdown "Then ask in any chat, for example: *find our onboarding page and list its open questions* Agents' changes through it still ask you."
        ]
