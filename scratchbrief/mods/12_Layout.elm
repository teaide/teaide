module Layout exposing (arrangement, arrangementFeed, commit)

{-| Layout (TeaIDE): the integration's calls over MCP.
-}

import Agent exposing (Task)
import Json.Decode as Decode
import Json.Encode as Encode
import Live


{-| The owner's arrangement of the workspace pack on one device: per layout, sizes, shown docks and panes, picked views, placed views, the maximized pane, files marked viewed; and the device's open documents.

Only reads.
Arguments (Encode.object):
    device : string - The device's id: the viewer id the shell keeps per browser, or a paired device's id.
    form : object - The form of the device: {tag: desktop | tablet | phone}.
-}
arrangement : Encode.Value -> Task String Decode.Value
arrangement arguments =
    Elm.Kernel.Agent.call "layout.arrangement" arguments


{-| Live data of arrangement: it arrives again whenever it changes.
-}
arrangementFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
arrangementFeed arguments toMsg =
    Live.listen ("mcp:layout/arrangement?" ++ Encode.encode 0 arguments) toMsg


{-| Records one finished gesture's changes to the owner's arrangement of a named layout, as the shell commits them.

Changes data: a person confirms the call.
Arguments (Encode.object):
    device : string - The device's id: the viewer id the shell keeps per browser, or a paired device's id.
    form : object - The form of the device: {tag: desktop | tablet | phone}.
    layout : string - The named layout the changes belong to; documents belong to every layout.
    changes : array - Each with its tag: resized {split, sizes: [{pane, size}]}, folded {pane, fold}, picked {host, item}, arranged {groups: [{tabs, active}], focused}, marked {review, file, mark}, placed {view, place: stacked {stack, index} | floating {x, y, width, height}}, unplaced {view}, maximized {pane: left|right|bottom|editors}, restored, reset.
-}
commit : Encode.Value -> Task String Decode.Value
commit arguments =
    Elm.Kernel.Agent.call "layout.commit" arguments
