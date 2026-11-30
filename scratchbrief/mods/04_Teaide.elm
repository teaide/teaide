module Teaide exposing (activeFileFeed, createWidget, openFile)

{-| TeaIDE itself. createWidget writes widgets/Name.elm over one integration tool from { integration, tool, arguments, name (optional) }, answers { widget }, and fails with a problem code. openFile opens { path, line (optional), column (optional), changes (optional: "head" or "index", to compare the file with its last commit or its staged version), commit (optional: a commit hash, to show what that commit changed in the file) } in the Code screen of the person who pressed, answers { path }, and fails with unattended when nobody pressed, or with malformed. activeFileFeed follows the file open in the Code screen as { path }, path null when none is.
-}

import Agent exposing (Task)
import Json.Decode as Decode
import Json.Encode as Encode
import Live


activeFileFeed : (Decode.Value -> msg) -> Sub msg
activeFileFeed toMsg =
    Live.listen "teaide.active_file" toMsg


createWidget : Encode.Value -> Task String Decode.Value
createWidget arguments =
    Elm.Kernel.Agent.call "teaide.create_widget" arguments


openFile : Encode.Value -> Task String Decode.Value
openFile arguments =
    Elm.Kernel.Agent.call "teaide.open_file" arguments
