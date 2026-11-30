module Os exposing (proposeLayer, proposeLayerFeed)

{-| Workspace OS (TeaIDE): the integration's calls over MCP.
-}

import Agent exposing (Task)
import Json.Decode as Decode
import Json.Encode as Encode
import Live


{-| Proposes a layer of the workspace program: an Elm module exposing `layer : Layer.Layer msg` (see the Layer library), as the main file of a scope: person (every project), person_here (this project) or project. The core builds the stack with it apart from the running one; if it builds, the proposal waits in the person's review queue with its preview and capability diff, and changes nothing until the person accepts it. Answers {proposal, path, changes, capabilities}, or {code: does_not_build, failure} with the compiler's report.

Only reads.
Arguments (Encode.object):
    scope : string - person, person_here or project.
    source : string - The whole Elm module.
-}
proposeLayer : Encode.Value -> Task String Decode.Value
proposeLayer arguments =
    Elm.Kernel.Agent.call "os.propose_layer" arguments


{-| Live data of proposeLayer: it arrives again whenever it changes.
-}
proposeLayerFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
proposeLayerFeed arguments toMsg =
    Live.listen ("mcp:os/propose_layer?" ++ Encode.encode 0 arguments) toMsg
