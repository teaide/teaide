module StripeApp exposing (main)

{-| Stripe: what the app brings and how to start; agents in any chat use its tools.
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
    Widget.panel "Stripe"
        [ Widget.markdown "Customers, products, prices, payment links and invoices in your Stripe account, as you. Built on Stripe's official MCP server at mcp.stripe.com. Choose a sandbox (test mode) when you sign in to try it safely."
        , Widget.markdown "Sign in once: open Integrations, find Stripe and press Connect. You sign in on stripe.com as yourself; the tokens stay in this app's own folder on this machine. Pick a sandbox on Stripe's consent page to stay in test mode."
        , Widget.markdown "Then ask in any chat, for example: *create a test product called Pro at 20 dollars a month* Agents' changes through it still ask you."
        ]
