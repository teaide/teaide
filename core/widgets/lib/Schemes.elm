module Schemes exposing (list, read)

{-| The schemes apps serve (`recipes:`, `scratch:`), each the folder `/<scheme>` too, read from a widget: `list` gives a
folder's entries and `read` a file's text, by a path under the scheme, "" for its root. A failure is `missing: <path>`,
`refused: <why>`, or `offline: <why>` while the scheme's server is not running or cannot be reached.
-}

import Agent exposing (Task)
import Scheme


list : String -> String -> Task String (List Scheme.Entry)
list scheme folder =
    Elm.Kernel.Agent.call "schemes.list" { path = folder, scheme = scheme }


read : String -> String -> Task String String
read scheme path =
    Elm.Kernel.Agent.call "schemes.read" { path = path, scheme = scheme }
