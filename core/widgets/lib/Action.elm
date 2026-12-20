module Action exposing (Action(..), Arrangement(..), Ref(..), Tiler(..), Toward(..))

{-| What the shell does at once when the person presses something a program placed, with no round trip to the core: show, hide or toggle a view of the desktop, open something, open the palette on a prefix, ask an agent about something waiting for the person, switch to a named layout, choose an item under a key (the person's own choice, which `Widget.choice` shows; a program never sees it), wait for the next key of a leader sequence (`Lead`: the bindings whose chord holds `Desktop.Leader`), arrange the tiles of a tiled centre, or several of these in order; or tell the program that placed it a message.
-}


type Action msg
    = Show String
    | Hide String
    | Toggle String
    | Open Ref
    | Palette String
    | AskAgent String  -- start a chat in Chats about what waits for the person under this key (Waiting for you), with it attached
    | Switch String
    | Choose String String
    | Lead
    | Arrange Arrangement
    | Steps (List (Action msg))  -- run in order in the shell; a Tell among them is left out
    | Tell msg


{-| What the person does to the tiles of a tiled centre (`Desktop.Tiles`): move the focus, swap the focused tile with a neighbour, move its edge, show a workspace, send the focused tile to one, make it the master, step through the tiles in order, lay the workspace out (a layout, the next one, one tile at a time, the other axis), close the focused tile, open a view in a new tile (a terminal is a new terminal each time), or open the next document in a new tile instead of the focused one (the palette opens on the prefix); and on a start screen (`Desktop.Start`): go back to the start screen, step through the recent apps (the switcher), pin the app on screen to the start screen or unpin it, and list everything that can be pinned.
-}
type Arrangement
    = FocusTile Toward
    | SwapTile Toward
    | ResizeTile Toward
    | ShowSpace Int
    | SendToSpace Int
    | PromoteTile
    | StepTile Int
    | Lay Tiler
    | NextLayout
    | ToggleMonocle
    | TurnTiles
    | CloseTile
    | Spawn String
    | NewTile String
    | ShowStart
    | SwitchApp Int
    | PinApp
    | AllApps


type Toward
    = Leftward
    | Rightward
    | Upward
    | Downward


{-| How a tiled layout turns the order of the tiles into splits: halving what is left at each step, one master and a stack of the rest, or equal parts.
-}
type Tiler
    = Dwindle
    | Master
    | Even


{-| Something the shell can open as a document: a file, a line of a file, the review of a staged diff, the review of the newest change waiting, a widget in a tab of its own, or one of the shell's own places: the agents board, the gallery of every widget as a card, the projects and hosts, the IDE Store (all of it, or only its integrations: the apps that feed Waiting for you), and Home's account sheet (Sign in, or Your devices).
-}
type Ref
    = File String
    | Line String Int
    | Review String
    | NewestReview
    | Hosted String
    | AgentsBoard
    | Gallery
    | Projects
    | Store
    | StoreIntegrations
    | Account
    | Thread String
