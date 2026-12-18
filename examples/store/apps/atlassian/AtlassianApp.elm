module AtlassianApp exposing (main)

{-| Jira and Confluence: what the app brings and how to start; agents in any chat use its tools.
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
    Widget.panel "Jira and Confluence"
        [ Widget.markdown "Jira issues and Confluence pages in your Atlassian sites: search, read, create and update, as you. Built on Atlassian's official Rovo MCP server at mcp.atlassian.com."
        , Widget.markdown "Sign in once: open Integrations, find Jira and Confluence and press Connect. You sign in on atlassian.com as yourself; the tokens stay in this app's own folder on this machine. Your organisation's admin may have to allow it in Atlassian's domain controls."
        , Widget.markdown "Then ask in any chat, for example: *summarise the open bugs in the PAY project* Agents' changes through it still ask you."
        ]
