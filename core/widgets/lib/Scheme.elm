module Scheme exposing (Entry, Kind(..), Request(..), Response(..), Server)

{-| The scheme protocol: what a server for a scheme (`recipes:`, `game:`, `s3:`) answers. A request names a path
under the scheme, "" for its root; a server answers from its model and may change the model, as a write does. A
filesystem is a server whose paths are files and folders. TeaIDE does not route a scheme to an app yet: an app calls
its own `answer` from its view, and the same `Server` is what the host will mount (docs/apps.md).
-}


{-| What is asked of a server: the entries of a folder, a file's text, a write of a file's whole text, or a removal.
-}
type Request
    = List String
    | Read String
    | Write String String
    | Remove String


{-| What a server answers: a folder's entries, a file's text, that a write or a removal is done, that nothing is at
the path, or that the server does not allow it, with why.
-}
type Response
    = Listing (List Entry)
    | Contents String
    | Done
    | Missing String
    | Refused String


{-| Whether an entry is a file or a folder.
-}
type Kind
    = File
    | Folder


{-| One entry of a folder: its name within the folder, its kind and its size in bytes (0 for a folder).
-}
type alias Entry =
    { name : String, kind : Kind, size : Int }


{-| A server: the scheme it answers, and how it answers a request from its model.
-}
type alias Server model =
    { scheme : String, answer : Request -> model -> ( Response, model ) }
