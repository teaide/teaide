module AzureApp exposing (main)

{-| Azure: what the app brings and how to start; agents in any chat use its tools.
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
    Widget.panel "Azure"
        [ Widget.markdown "Storage, Cosmos DB, Key Vault, monitoring and more in your Azure subscriptions, as you. Built on Microsoft's Azure MCP Server (@azure/mcp, MIT), which runs on this machine with your own Azure sign-in."
        , Widget.markdown "It uses your Azure CLI sign-in in ~/.azure (az login); nothing to give here. Microsoft's server sends usage telemetry to Microsoft unless AZURE_MCP_COLLECT_TELEMETRY is false in your environment."
        , Widget.markdown "Then ask in any chat, for example: *list my storage accounts and their regions* Agents' changes through it still ask you."
        ]
