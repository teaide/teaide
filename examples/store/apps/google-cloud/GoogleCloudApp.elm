module GoogleCloudApp exposing (main)

{-| Google Cloud: what the app brings and how to start; agents in any chat use its tools.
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
    Widget.panel "Google Cloud"
        [ Widget.markdown "Run gcloud for your Google Cloud projects, as you. Built on Google Cloud's gcloud MCP server (@google-cloud/gcloud-mcp, Apache-2.0), which runs on this machine with your own gcloud sign-in."
        , Widget.markdown "It needs the gcloud CLI installed and signed in (gcloud auth login). It uses your sign-in in ~/.config/gcloud; nothing to give here."
        , Widget.markdown "Then ask in any chat, for example: *list the Cloud Run services in my default project* Agents' changes through it still ask you."
        ]
