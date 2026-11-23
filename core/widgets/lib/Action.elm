module Action exposing (Action(..), Ref(..))

{-| What the shell does at once when the person presses something a program placed, with no round trip to the core: show, hide or toggle a view of the desktop, open something, open the palette on a prefix, switch to a named layout, choose an item under a key (the person's own choice, which `Widget.choice` shows; a program never sees it), or several of these in order; or tell the program that placed it a message.
-}


type Action msg
    = Show String
    | Hide String
    | Toggle String
    | Open Ref
    | Palette String
    | Switch String
    | Choose String String
    | Steps (List (Action msg))  -- run in order in the shell; a Tell among them is left out
    | Tell msg


{-| Something the shell can open as a document: a file, a line of a file, the review of a staged diff, a widget in a tab of its own, or one of the shell's own places: the agents board, the gallery of every widget as a card, the projects and hosts.
-}
type Ref
    = File String
    | Line String Int
    | Review String
    | Hosted String
    | AgentsBoard
    | Gallery
    | Projects
