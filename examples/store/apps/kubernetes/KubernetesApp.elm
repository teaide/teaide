module KubernetesApp exposing (main)

{-| Kubernetes: what the app brings and how to start; agents in any chat use its tools.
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
    Widget.panel "Kubernetes"
        [ Widget.markdown "Pods, deployments, logs, events and Helm releases in your clusters, as you. Built on the Kubernetes MCP server from the containers project (kubernetes-mcp-server, Apache-2.0), which runs on this machine with your own kubeconfig."
        , Widget.markdown "It uses your kubeconfig (~/.kube/config) and its current context; nothing to give here. It reaches the clusters your kubeconfig names."
        , Widget.markdown "Then ask in any chat, for example: *which pods are crash-looping in the staging namespace?* Agents' changes through it still ask you."
        ]
