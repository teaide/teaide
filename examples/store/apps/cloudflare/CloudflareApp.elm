module CloudflareApp exposing (main)

{-| Cloudflare: what the app brings and how to start; agents in any chat use its tools.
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
    Widget.panel "Cloudflare"
        [ Widget.markdown "Workers, R2, KV, DNS and the rest of the Cloudflare API in your accounts, as you. Built on Cloudflare's official MCP server at mcp.cloudflare.com."
        , Widget.markdown "Sign in once: open Integrations, find Cloudflare and press Connect. You sign in on cloudflare.com as yourself; the tokens stay in this app's own folder on this machine."
        , Widget.markdown "Then ask in any chat, for example: *list my Workers and when each was last deployed* Agents' changes through it still ask you."
        ]
