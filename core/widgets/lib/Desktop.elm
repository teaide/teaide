module Desktop exposing
    ( Binding
    , Center(..)
    , Chord
    , Command
    , Desktop
    , Dock
    , Frame
    , Grid(..)
    , HeaderItem(..)
    , Indicator(..)
    , Layout
    , Mark(..)
    , Modifier(..)
    , Rule
    , Shown(..)
    , Shows(..)
    , Side(..)
    , StatusItem
    , StatusShows(..)
    , System(..)
    , Trigger(..)
    , View
    , When(..)
    , dock
    , hidden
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

import Action exposing (Action, Ref)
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


{-| A key and the modifiers held with it; `Mod` is ⌘ on a Mac and Ctrl elsewhere.
-}
type alias Chord =
    { key : String, modifiers : List Modifier }


{-| A modifier key.
-}
type Modifier
    = Mod
    | Shift
    | Alt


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


{-| What a rule waits for: the desktop came up for the person, or the person entered a named layout.
-}
type Trigger
    = Started
    | Entered String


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


{-| A view only the shell draws, because it is trusted or native: the evidence for the review in the active tab (what the agent claims, what was checked, what the person decided), the agents board, the Ask threads, the active editor's outline, and the problems the language servers found in the open files.
-}
type System
    = Evidence
    | Board
    | Threads
    | Outline
    | Problems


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


{-| What the centre opens the first time the person comes; the last one is in front.
-}
type Center
    = Documents (List Ref)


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


{-| A fact only the shell knows: the editor's cursor, indentation, encoding and language, the open files' problems, the connection to the core, and the notification bell.
-}
type Indicator
    = CursorPosition
    | IndentWidth
    | FileEncoding
    | FileLanguage
    | OpenProblems
    | CoreConnection
    | NoticeBell


{-| What the header holds after TeaIDE's name: a menu the program fills, and the shell's own parts: the command centre (it opens the palette), the layout menu, the review queue with its count, the notification panel, and the people here.
-}
type HeaderItem msg
    = Menu { id : String, icon : Icon, text : String, items : List ( String, Action msg ) }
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

