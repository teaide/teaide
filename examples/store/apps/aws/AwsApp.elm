module AwsApp exposing (main)

{-| AWS: what the app brings and how to start; agents in any chat use its tools.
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
    Widget.panel "AWS"
        [ Widget.markdown "Ask about and work with your AWS accounts through AWS's official MCP server, signed with your own AWS credentials on this machine. Built on AWS's MCP proxy (mcp-proxy-for-aws, Apache-2.0); your keys never leave this machine."
        , Widget.markdown "It uses the AWS credentials you already have in ~/.aws (aws configure or aws sso login). Nothing to give here; it reaches AWS as the profile you use."
        , Widget.markdown "Then ask in any chat, for example: *which EC2 instances are running in eu-west-1?* Agents' changes through it still ask you."
        ]
