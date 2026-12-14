module Desktop exposing
    ( Binding
    , Center(..)
    , Chord
    , Command
    , Desktop
    , Dock
    , Frame
    , Grid(..)
    , Group
    , HomeScreen
    , HeaderItem(..)
    , Indicator(..)
    , Kind(..)
    , Layout
    , Mark(..)
    , Modifier(..)
    , Page
    , Pin(..)
    , Pinned
    , Rule
    , Shown(..)
    , Shows(..)
    , Side(..)
    , Space
    , StatusItem
    , StatusShows(..)
    , System(..)
    , Tile(..)
    , Tiling(..)
    , Trigger(..)
    , View
    , When(..)
    , dock
    , hidden
    , page
    , paged
    )

{-| A workspace pack's desktop: the views it offers, the named layouts that place them (the first is the default), the status bar, the header, the palette's commands, the key bindings and the rules that place views when something happens. The shell draws it, keeps the person's arrangement (sizes, shown views, open documents) on top, and runs every resize, switch and drag itself; the program only says what exists and where it starts.

    main =
        Live.program { init = ..., update = ..., view = desktop, subscriptions = ... }

    desktop model =
        { views = [ explorer, terminal, agents ]
        , layouts = [ { name = "Code", frame = code } ]
        , status = [ { id = "branch", side = Desktop.Leading, rank = 0, shows = Desktop.Fact { icon = Just Widget.BranchIcon, text = model.branch, tip = "The current branch", run = Nothing } } ]
        , header = [ Desktop.CommandCentre, Desktop.ReviewQueue ]
        , commands = [ { id = "show-explorer", title = "Show the Explorer", run = Action.Show "explorer", when = Desktop.Always } ]
        , keys = [ { chord = { key = "e", modifiers = [ Desktop.Mod, Desktop.Shift ] }, run = Action.Show "explorer", when = Desktop.Always } ]
        , rules = [ { on = Desktop.Entered "Review", run = Action.Show "evidence" } ]
        }

-}

import Action exposing (Action, Ref, Tiler)
import Widget exposing (Axis, Icon, Widget)


type alias Desktop msg =
    { views : List (View msg)
    , layouts : List Layout
    , status : List (StatusItem msg)
    , header : List (HeaderItem msg)
    , commands : List (Command msg)
    , keys : List (Binding msg)
    , rules : List (Rule msg)
    }


{-| A command of the palette: its id, its title, what it runs, and when it is offered.
-}
type alias Command msg =
    { id : String, title : String, run : Action msg, when : When }


{-| A key binding the shell resolves itself, with no round trip. The palette, Escape, the review queue's keys and safe mode are the system's: a layer that binds them does not build.
-}
type alias Binding msg =
    { chord : Chord, run : Action msg, when : When }


{-| A key and the modifiers held with it; `Mod` is ⌘ on a Mac and Ctrl elsewhere. `Leader` means the key comes after the desktop's leader, the binding whose action is `Action.Lead` (⌘; then H, as tmux's prefix), so a tiled preset's keys never take a key from the editor or the terminal.
-}
type alias Chord =
    { key : String, modifiers : List Modifier }


{-| A modifier key.
-}
type Modifier
    = Mod
    | Shift
    | Alt
    | Leader


{-| When a command or a binding is offered: always, in a named layout, or a combination.
-}
type When
    = Always
    | InLayout String
    | Unless When
    | AllOf (List When)
    | AnyOf (List When)


{-| What to do once when something happens; a rule never runs again on the same occurrence, so it never fights the person who moved what it placed.
-}
type alias Rule msg =
    { on : Trigger, run : Action msg }


{-| What a rule waits for: the desktop came up for the person, the person entered a named layout, or an agent's change became ready for review (once per change; `Action.NewestReview` is that change's review).
-}
type Trigger
    = Started
    | Entered String
    | ChangeStaged


{-| Something a layout places: its id (the person's arrangement keys it by this), its title, its rail icon and mark, and what it shows.
-}
type alias View msg =
    { id : String, title : String, icon : Icon, mark : Mark, shows : Shows msg }


{-| What a rail item carries beside its icon: nothing, a dot (something there needs the person), or a count.
-}
type Mark
    = Unmarked
    | Dotted
    | Counted Int


{-| What a view shows: a tree this program draws, another widget (a process of its own) by name, a view the shell draws itself, or a document: its rail item opens it in the editor area instead of a dock.
-}
type Shows msg
    = Drawn (Widget msg)
    | WidgetNamed String
    | System System
    | Opens Ref


{-| A view only the shell draws, because it is trusted or native: the evidence for the review in the active tab (what the agent claims, what was checked, what the person decided), the agents board, the Ask threads, the active editor's outline, the problems the language servers found in the open files, the hints: the desktop's keys and the ways to open something (an empty editor's watermark; a file opened from it takes its tile over), and the diff: the review the person picked, else the newest change waiting, with Accept and Ask for changes (a canvas's review mode); and the project's shared browser.
-}
type System
    = Evidence
    | Board
    | Threads
    | Outline
    | Problems
    | Hints
    | Diff
    | Browser


{-| A named arrangement of the views.
-}
type alias Layout =
    { name : String, frame : Frame }


{-| Where views stand in a layout: the rail's items at the top and at its foot, the three docks, and the documents the centre opens first.
-}
type alias Frame =
    { rail : List String, foot : List String, left : Dock, right : Dock, bottom : Dock, center : Center }


{-| A dock: the views it holds, its first size in pixels, and whether it starts shown.
-}
type alias Dock =
    { grid : Maybe Grid, size : Int, shown : Shown }


{-| Whether a dock shows.
-}
type Shown
    = Shown
    | Hidden


{-| The centre: the documents it opens the first time the person comes (the last one in front), the documents with a view of the desktop filling the centre while none is open (a start surface: the start prompt, the projects, the setup), a canvas: a view that always fills the centre while the documents live in the code panel to its left (the dock `"code"`, hidden until the person summons it or goes to a definition), tiles: the whole centre a tiling of views and documents over workspaces, as a tiling window manager has them, a start screen: groups of live tiles, each opening its thing full screen, or a home screen: a dock and pages of widgets (docs/home.md).
-}
type Center
    = Documents (List Ref)
    | Welcome String
    | Canvas String
    | Tiles (List Space)
    | Start (List Group)
    | Home HomeScreen


{-| A home screen: the dock's apps in order, and the pages of widgets after the first (the first page is the prompt, and an agent's decision card when one needs the person).
-}
type alias HomeScreen =
    { dock : List Pin, pages : List Page }


{-| A page of widgets on a grid four cells wide and three high, each widget in order in the first place it fits, read row by row: a small widget is one cell, a medium one cell wide and two high, a wide one (an agent) two wide and one high, a large one (a decision card) two by two. Built only by `page` and `paged`, so no page holds more than its cells.
-}
type Page
    = Page (List Pinned)


{-| A group of live tiles on a start screen: its header and its tiles in order (the start screen packs them on its grid in this order).
-}
type alias Group =
    { name : String, tiles : List Pinned }


{-| A live tile: what it is pinned to, and its size.
-}
type alias Pinned =
    { pin : Pin, size : Widget.TileSize }


{-| What a live tile is pinned to: a view of the desktop, a document, a palette command (by its id), an agent's goal (by its id), an Ask thread (by its id), or an integration (by its name).
-}
type Pin
    = ViewPin String
    | DocumentPin Ref
    | CommandPin String
    | AgentPin String
    | ThreadPin String
    | IntegrationPin String


{-| A workspace of a tiled centre, numbered by its place (the first is 1, at most 9): its name, its layout, the tiles it starts with in order (the first is the master), and the kinds of document that open on it wherever the person is (i3's assign): a review opened while the person works on another workspace lands there and marks it.
-}
type alias Space =
    { name : String, tiling : Tiling, tiles : List Tile, takes : List Kind }


{-| How a workspace lays its tiles out: tiled by a layout along an axis, or one tile at a time with a switcher (monocle), coming back to that layout.
-}
type Tiling
    = Tiled Tiler Axis
    | Monocle Tiler Axis


{-| A tile: a view of the desktop, or a document.
-}
type Tile
    = ViewTile String
    | DocumentTile Ref


{-| A kind of document a workspace takes: files, reviews, screens (widgets in a tab of their own), and the shell's places (the board, the gallery, the projects).
-}
type Kind
    = Files
    | Reviews
    | Screens
    | Places


{-| A dock's arrangement: a split of two or more weighted parts, or a stack that shows one of its views (the rail picks it in the left dock, tabs elsewhere).
-}
type Grid
    = Split Axis ( Int, Grid ) ( Int, Grid ) (List ( Int, Grid ))
    | Stack (List String) String (List String)


{-| A status bar item: its id, its side, its rank on that side (lower first), and what it shows.
-}
type alias StatusItem msg =
    { id : String, side : Side, rank : Int, shows : StatusShows msg }


{-| A side of the status bar.
-}
type Side
    = Leading
    | Trailing


{-| What a status item shows: a fact the program knows, or something only the shell knows.
-}
type StatusShows msg
    = Fact { icon : Maybe Icon, text : String, tip : String, run : Maybe (Action msg) }
    | Indicator Indicator


{-| A fact only the shell knows: the editor's cursor, indentation, encoding and language, the open files' problems, the connection to the core, the notification bell, and for a tiled centre the workspaces (a tag each, the current one and the marked ones), the current workspace's layout (a menu), the focused tile's title, the review queue with what waits, and the command centre (it opens the palette) for a desktop with no header.
-}
type Indicator
    = CursorPosition
    | IndentWidth
    | FileEncoding
    | FileLanguage
    | OpenProblems
    | CoreConnection
    | NoticeBell
    | Workspaces
    | TileLayout
    | TileTitle
    | QueueCount
    | Commands


{-| What the header holds after TeaIDE's name: a menu the program fills (its items in one run, or in sections under headings), a switch between named layouts (the modes, each with its key and the second with the count of what waits for review), a button that summons and dismisses a dock (`"code"`, `"left"`, `"bottom"`, `"right"`), and the shell's own parts: the command centre (it opens the palette), the layout menu, the review queue with its count, the notification panel, and the people here. A desktop with no header items has no header: its status bar is its only bar.
-}
type HeaderItem msg
    = Menu { id : String, icon : Icon, text : String, items : List ( String, Action msg ) }
    | Sections { id : String, icon : Icon, text : String, sections : List { heading : String, items : List ( String, Action msg ) } }
    | Modes (List String)
    | Summon { dock : String, icon : Icon, text : String }
    | CommandCentre
    | LayoutMenu
    | ReviewQueue
    | NoticePanel
    | People


dock : Int -> List String -> Dock
dock size views =
    case views of
        first :: rest ->
            { grid = Just (Stack [] first rest), size = size, shown = Shown }

        [] ->
            { grid = Nothing, size = size, shown = Hidden }


hidden : Dock -> Dock
hidden placed =
    { placed | shown = Hidden }


page : List Pinned -> Maybe Page
page widgets =
    let
        spots =
            List.concatMap (\y -> List.map (\x -> ( x, y )) (List.range 0 3)) (List.range 0 2)

        covered ( x, y ) size =
            let
                ( wide, high ) =
                    case size of
                        Widget.Small ->
                            ( 1, 1 )

                        Widget.Medium ->
                            ( 1, 2 )

                        Widget.Wide ->
                            ( 2, 1 )

                        Widget.Large ->
                            ( 2, 2 )
            in
            List.concatMap (\down -> List.map (\across -> ( x + across, y + down )) (List.range 0 (wide - 1))) (List.range 0 (high - 1))

        placed pinned taken =
            Maybe.andThen
                (\cells ->
                    Maybe.map (\more -> more ++ cells)
                        (List.head
                            (List.filter (List.all (\( x, y ) -> x < 4 && y < 3 && not (List.member ( x, y ) cells)))
                                (List.map (\spot -> covered spot pinned.size) spots)
                            )
                        )
                )
                taken
    in
    Maybe.map (\_ -> Page widgets) (List.foldl placed (Just []) widgets)


paged : List Pinned -> List Page
paged widgets =
    let
        step pinned filled =
            case filled of
                current :: done ->
                    Maybe.withDefault ([ pinned ] :: current :: done) (Maybe.map (\_ -> (current ++ [ pinned ]) :: done) (page (current ++ [ pinned ])))

                [] ->
                    [ [ pinned ] ]
    in
    List.filterMap page (List.reverse (List.foldl step [] widgets))
