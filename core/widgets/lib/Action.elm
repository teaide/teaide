module Action exposing (Action(..), Ref(..))

{-| What the shell does at once when the person presses something a program placed, with no round trip to the core: show, hide or toggle a view of the desktop, open something, open the palette on a prefix, switch to a named layout; or tell the program that placed it a message.
-}


type Action msg
    = Show String
    | Hide String
    | Toggle String
    | Open Ref
    | Palette String
    | Switch String
    | Tell msg


{-| Something the shell can open as a document: a file, a line of a file, the review of a staged diff, or a widget in a tab of its own.
-}
type Ref
    = File String
    | Line String Int
    | Review String
    | Hosted String
