module Chrome exposing (Binding, Center(..), Chord, Command, Desktop, Handlers, HomeParts, Indicator(..), Layout, Link(..), Mark(..), Modifier(..), Parts, Said(..), Scene, Shows(..), Span(..), StartParts, TiledParts, View, When(..), chordText, decoder, dockVisibility, floating, hiding, home, mosaic, moving, offered, opening, placedViews, pressed, reviewMode, saved, scene, showing, tiling, toggling, view, visible, zooming)

{-| The compositor's chrome for a workspace pack: it reads the pack's desktop (views, named layouts, status items, header) and draws it with the person's arrangement on top: the header, the activity rail, the three docks around the editor area, views floating over them, and the status bar. Every resize, switch, toggle, move, float and zoom happens here at once and is committed once per gesture; the pack only says what exists and where it starts. Views and editors are surfaces: their bodies live in one flat layer positioned over empty slots (`x-layer`, `x-slot`, docs/os.md §4.5), so moving them never recreates them.

The desktop is the workspace program's: the starter and every layer over it already applied in the core, its palette commands and key bindings offered in the layout they name (`offered`, `pressed`), its rules fired by the shell once per trigger (`Rules`). A view moves to the end of a stack, or of a dock's first stack (a new one when the dock is empty), and shows there with its dock (`moving`). `saved` writes the scene as the frame a pack ships (`Desktop.Frame` on the wire): each stack showing what the person picked, splits weighted by the sizes the person left, docks at their sizes; a frame has no floating views, so a floating view goes back to where it stood before it floated.
-}

import Arrange exposing (Arrangement, Change(..), Visibility(..))
import HomeScreen
import Ui.Os
import Mosaic
import Placement
import Presets
import Start
import Rules
import Springboard
import System
import Protocol exposing (FramePane(..))
import Tiles
import Tiling
import Ui
import Ui.Content
import Ui.Ide
import Ui.Shell
import Dict
import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Html.Keyed
import Json.Decode as Decode
import Json.Encode as Encode
import Widget exposing (Act(..), Icon, Widget)


type alias Desktop msg =
    { views : List (View msg)
    , layouts : List Layout
    , status : List (Item msg)
    , header : List (Head msg)
    , commands : List (Command msg)
    , keys : List (Binding msg)
    , rules : List ( Rules.Trigger, msg )
    , leader : Maybe Chord
    , launchers : List ( Chord, Launcher )
    , chords : List ( String, Chord )
    }


{-| A start screen's key that the compositor takes before the editor or the terminal: back to Start, or a step through the recent apps.
-}
type Launcher
    = ToStart
    | NextApp
    | PreviousApp


{-| A palette command of the desktop, with the chord of the binding that runs the same action, if any.
-}
type alias Command msg =
    { id : String, title : String, run : msg, keys : String, when : When }


type alias Binding msg =
    { chord : Chord, run : msg, when : When }


type alias Chord =
    { key : String, modifiers : List Modifier }


{-| A modifier; `Leader` is the desktop's leader pressed before the key.
-}
type Modifier
    = Mod
    | Shift
    | Alt
    | Leader


{-| When a command or a binding is offered.
-}
type When
    = Always
    | InLayout String
    | Unless When
    | AllOf (List When)
    | AnyOf (List When)


type alias View msg =
    { id : String, title : String, icon : Icon, mark : Mark, shows : Shows msg }


{-| What a rail item carries beside its icon.
-}
type Mark
    = Unmarked
    | Dotted
    | Counted Int


type Shows msg
    = Drawn (Widget msg)
    | Named String
    | Evidence
    | BoardView
    | ThreadsView
    | OutlineView
    | ProblemsView
    | HintsView
    | DiffView
    | Opening Widget.Ref


type alias Layout =
    { name : String, frame : Frame }


type alias Frame =
    { rail : List String, foot : List String, left : Dock, right : Dock, bottom : Dock, center : Center }


{-| The centre: the documents it opens first, the documents with a view filling the centre while none is open (a start surface), a view that always fills it with the documents in the code panel to its left, a tiling of views and documents over workspaces, a start screen of groups of live tiles, or a home screen: its dock's apps and its pages of widgets after the first.
-}
type Center
    = Opened (List Widget.Ref)
    | Welcoming String
    | Canvassed String
    | Tiled (List Tiles.Space)
    | Started (List Mosaic.Group)
    | Homed { dock : List String, pages : List Springboard.Page }


type alias Dock =
    { grid : Maybe Placement.Grid, size : Int, shown : Visibility }


{-| A side of the status bar.
-}
type Side
    = Leading
    | Trailing


type alias Item msg =
    { id : String, side : Side, rank : Int, shows : Fact msg }


{-| What a status item shows: a fact of the program, or one only the shell knows.
-}
type Fact msg
    = Fact { icon : Maybe Icon, text : String, tip : String, run : Maybe msg }
    | Indicator Indicator


type Indicator
    = CursorPosition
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


{-| How much room the frame has: enough for its docks beside the editor area, or too little for them at their least widths (under 770 px) so one region shows at a time, the one in front, picked from a switcher.
-}
type Span
    = Wide
    | Narrow FramePane


{-| Whether the shell is connected to the core.
-}
type Link
    = Linked
    | Unlinked


type Head msg
    = Menu { id : String, icon : Icon, text : String, sections : List { heading : String, items : List ( String, Maybe msg ) } }
    | ModeSwitch (List String)
    | Summoner { dock : String, icon : Icon, text : String }
    | CommandCentre
    | LayoutMenu
    | ReviewQueue
    | NoticePanel
    | People


{-| What the chrome asks of the shell when the person acts on it; a gesture's changes arrive together and are committed once, and `quieted` drops a status message once it has faded.
-}
type alias Handlers msg =
    { act : Act -> msg
    , arrange : List Change -> msg
    , save : msg
    , palette : msg
    , queue : msg
    , notices : msg
    , quieted : Int -> msg
    , tiles : Tiles.Event -> msg
    , start : Start.Event -> msg
    , front : FramePane -> msg
    }


{-| A routine event the status bar says for a moment, by its number: news, or a caution about what the person did (visual.md 2.14).
-}
type Said
    = Told Int String
    | Warned Int String


{-| What only the shell draws or knows, handed to the chrome: the editor area, the trusted views, any widget by name, and the facts of the header and the status bar.
-}
type alias Parts msg =
    { editors : Html msg
    , surfaces : List ( String, Html msg )
    , evidence : Html msg
    , board : Html msg
    , threads : Html msg
    , toasts : Html msg
    , outline : Html msg
    , diagnostics : Html msg
    , said : Maybe Said
    , widget : String -> Maybe (Widget msg)
    , waiting : Int
    , reviewing : Int
    , unread : Int
    , notices : Visibility
    , people : Html msg
    , connected : Link
    , problems : { errors : Int, warnings : Int }
    , cursor : Maybe Int
    , language : Maybe String
    , tiled : Maybe (TiledParts msg)
    , start : Maybe (StartParts msg)
    , home : Maybe (HomeParts msg)
    , opened : Int
    , tabs : Int
    , notice : Html msg
    , diff : Html msg
    , back : Maybe { label : String, run : msg }
    , presets : Presets.Place -> Html msg
    , preset : String
    , switches : List (Ui.Shell.Switch msg)
    , you : { label : String, panel : List (Html msg) }
    , span : Span
    }


{-| What only the shell knows of a tiled centre: the tiling as it stands (the person's, over the documents open), each document tile's title bar, the compositor's session and the form of the device.
-}
type alias TiledParts msg =
    { tiling : Tiling.Tiling, documents : String -> Maybe (Tiles.Tile msg), session : Tiles.Session, form : Tiles.Form }


{-| What only the shell knows of a start screen: its session, the person's groups over the program's, the form of the device, each tile's live face, the app on screen and everything the All apps list offers.
-}
type alias StartParts msg =
    { session : Start.Session
    , mosaic : Mosaic.Mosaic
    , form : Start.Form
    , face : String -> Mosaic.Size -> Start.Face msg
    , app : Maybe { key : String, surface : Maybe String, title : String, detail : String, icon : String }
    , sections : List Start.Section
    }


{-| What only the shell knows of a home screen: its session, each widget's live face, the agents as live activities, the questions waiting (the first rises on the first page), the project's name when known, the prompt's words, the app on screen, the Chats app when it is the one and the key of its open chat, how much of a page a screen shows, the agents at work, what Edit home offers to add, the system layer's queue with Stop for an agent and the review queue for the rest, the open app's way back and forward, and for a guest whose TeaIDE it is and Leave.
-}
type alias HomeParts msg =
    { session : Start.Session
    , face : String -> Mosaic.Size -> Start.Face msg
    , activity : String -> Maybe HomeScreen.Activity
    , decisions : List HomeScreen.Decision
    , project : Maybe String
    , draft : String
    , modelChip : String -> Html msg
    , commandsKey : String
    , app : Maybe { key : String, surface : Maybe String, title : String, back : Maybe Start.Event }
    , chats : List (Html msg)
    , chat : Maybe String
    , screen : Springboard.Screen
    , working : Int
    , offered : List Start.Entry
    , held : System.Queue (Ui.Os.Notice msg)
    , stop : String -> msg
    , more : msg
    , history : { back : Maybe (Ui.Os.Action msg), forward : Maybe (Ui.Os.Action msg) }
    , nudge : Maybe { about : String, glyph : String, question : String, said : String, primary : Ui.Os.Action msg, secondary : Ui.Os.Action msg }
    , guest : Maybe { whose : String, onLeave : msg }
    }


mosaic : Scene -> Arrangement -> Maybe Mosaic.Mosaic
mosaic current arrangement =
    case current.layout.frame.center of
        Started declared ->
            Just (Maybe.withDefault (Mosaic.make declared) (Arrange.started current.layout.name arrangement))

        Homed _ ->
            Maybe.map (\found -> Mosaic.make [ { name = "", tiles = List.map (\key -> { key = key, size = Mosaic.Small }) found.dock ++ List.concatMap Springboard.tiles found.pages } ]) (home current arrangement)

        _ ->
            Nothing


home : Scene -> Arrangement -> Maybe { dock : List String, pages : List Springboard.Page }
home current arrangement =
    case current.layout.frame.center of
        Homed declared ->
            Just
                (Maybe.withDefault declared
                    (Maybe.map
                        (\edits -> { declared | pages = Springboard.edited edits declared.pages })
                        (Arrange.homed current.layout.name arrangement)
                    )
                )

        _ ->
            Nothing


decoder : Widget.Wiring msg -> Decode.Decoder (Desktop msg)
decoder wiring =
    let
        int =
            Encode.int

        key =
            Encode.string

        indexed decode =
            Decode.list Decode.value
                |> Decode.andThen
                    (\items ->
                        List.foldr (Decode.map2 (::)) (Decode.succeed [])
                            (List.indexedMap
                                (\index item ->
                                    case Decode.decodeValue (decode index) item of
                                        Ok decoded ->
                                            Decode.succeed decoded

                                        Err error ->
                                            Decode.fail (Decode.errorToString error)
                                )
                                items
                            )
                    )

        tagged =
            Decode.oneOf [ Decode.string, Decode.index 0 Decode.string ]

        markOf =
            tagged
                |> Decode.andThen
                    (\tag ->
                        case tag of
                            "Dotted" ->
                                Decode.succeed Dotted

                            "Counted" ->
                                Decode.map Counted (Decode.index 1 Decode.int)

                            _ ->
                                Decode.succeed Unmarked
                    )

        showsOf index =
            tagged
                |> Decode.andThen
                    (\tag ->
                        case tag of
                            "Drawn" ->
                                Decode.map Drawn (Decode.index 1 (Decode.map (Widget.Wired wiring [ key "views", int index, key "shows", int 1 ]) Decode.value))

                            "WidgetNamed" ->
                                Decode.map Named (Decode.index 1 Decode.string)

                            "Opens" ->
                                Decode.map Opening (Decode.index 1 Widget.refOf)

                            _ ->
                                Decode.index 1 Decode.string
                                    |> Decode.map
                                        (\system ->
                                            case system of
                                                "Board" ->
                                                    BoardView

                                                "Threads" ->
                                                    ThreadsView

                                                "Outline" ->
                                                    OutlineView

                                                "Problems" ->
                                                    ProblemsView

                                                "Hints" ->
                                                    HintsView

                                                "Diff" ->
                                                    DiffView

                                                _ ->
                                                    Evidence
                                        )
                    )

        viewOf index =
            Decode.map5 View
                (Decode.field "id" Decode.string)
                (Decode.field "title" Decode.string)
                (Decode.field "icon" Widget.iconOf)
                (Decode.field "mark" markOf)
                (Decode.field "shows" (showsOf index))

        dockOf =
            Decode.map3 Dock
                (Decode.field "grid" (Decode.oneOf [ Decode.index 1 gridDecoder |> Decode.map Just, Decode.succeed Nothing ]))
                (Decode.field "size" Decode.int)
                (Decode.field "shown" (Decode.map (\shown -> if shown == "Hidden" then Hidden else Shown) Decode.string))

        tilerOf =
            Decode.string
                |> Decode.map
                    (\tiler ->
                        case tiler of
                            "Dwindle" ->
                                Tiling.Dwindle

                            "Master" ->
                                Tiling.Master

                            _ ->
                                Tiling.Even
                    )

        axisOf =
            Decode.map (\axis -> if axis == "Down" then Tiling.Down else Tiling.Across) Decode.string

        spaceOf =
            Decode.map4
                (\name layout tiles takes ->
                    let
                        instanced =
                            List.foldl
                                (\tile ( keys, refs ) ->
                                    case tile of
                                        Viewed viewId ->
                                            let
                                                count =
                                                    List.length (List.filter (\key -> key == "view:" ++ viewId || String.startsWith ("view:" ++ viewId ++ "~") key) keys)
                                            in
                                            ( keys
                                                ++ [ if count == 0 then
                                                        "view:" ++ viewId

                                                     else
                                                        "view:" ++ viewId ++ "~" ++ String.fromInt (count + 1)
                                                   ]
                                            , refs
                                            )

                                        Documented ref ->
                                            ( keys ++ Maybe.withDefault [] (Maybe.map List.singleton (Tiles.documentKey ref)), refs ++ [ ref ] )
                                )
                                ( [], [] )
                                tiles
                    in
                    { name = name, layout = layout, tiles = Tuple.first instanced, refs = Tuple.second instanced, takes = takes }
                )
                (Decode.field "name" Decode.string)
                (Decode.field "tiling"
                    (Decode.map3
                        (\zoom tiler axis ->
                            if zoom == "Monocle" then
                                Tiling.Monocle tiler axis

                            else
                                Tiling.Tiled tiler axis
                        )
                        (Decode.index 0 Decode.string)
                        (Decode.index 1 tilerOf)
                        (Decode.index 2 axisOf)
                    )
                )
                (Decode.field "tiles"
                    (Decode.list
                        (Decode.index 0 Decode.string
                            |> Decode.andThen
                                (\tag ->
                                    if tag == "ViewTile" then
                                        Decode.map Viewed (Decode.index 1 Decode.string)

                                    else
                                        Decode.map Documented (Decode.index 1 Widget.refOf)
                                )
                        )
                    )
                )
                (Decode.field "takes"
                    (Decode.list
                        (Decode.map
                            (\kind ->
                                case kind of
                                    "Reviews" ->
                                        Tiles.Reviews

                                    "Screens" ->
                                        Tiles.Screens

                                    "Places" ->
                                        Tiles.Places

                                    _ ->
                                        Tiles.Files
                            )
                            Decode.string
                        )
                    )
                )

        pinOf =
            Decode.index 0 Decode.string
                |> Decode.andThen
                    (\tag ->
                        case tag of
                            "ViewPin" ->
                                Decode.map (\id -> Just ("view:" ++ id)) (Decode.index 1 Decode.string)

                            "CommandPin" ->
                                Decode.map (\id -> Just ("command:" ++ id)) (Decode.index 1 Decode.string)

                            "AgentPin" ->
                                Decode.map (\id -> Just ("agent:" ++ id)) (Decode.index 1 Decode.string)

                            "ThreadPin" ->
                                Decode.map (\id -> Just ("thread:" ++ id)) (Decode.index 1 Decode.string)

                            "IntegrationPin" ->
                                Decode.map (\id -> Just ("integration:" ++ id)) (Decode.index 1 Decode.string)

                            _ ->
                                Decode.map Tiles.documentKey (Decode.index 1 Widget.refOf)
                    )

        tilesOf =
            Decode.map (List.filterMap identity)
                (Decode.list
                    (Decode.map2 (\key size -> Maybe.map (\found -> { key = found, size = size }) key)
                        (Decode.field "pin" pinOf)
                        (Decode.field "size"
                            (Decode.map
                                (\size ->
                                    case size of
                                        "Small" ->
                                            Mosaic.Small

                                        "Wide" ->
                                            Mosaic.Wide

                                        "Large" ->
                                            Mosaic.Large

                                        _ ->
                                            Mosaic.Medium
                                )
                                Decode.string
                            )
                        )
                    )
                )

        homeOf =
            Decode.map2 (\dock pages -> Homed { dock = List.filterMap identity dock, pages = List.concatMap Springboard.paged pages })
                (Decode.field "dock" (Decode.list pinOf))
                (Decode.field "pages" (Decode.list (Decode.index 1 tilesOf)))

        groupOf =
            Decode.map2 (\name tiles -> { name = name, tiles = tiles })
                (Decode.field "name" Decode.string)
                (Decode.field "tiles" tilesOf)

        frameOf =
            Decode.map6 Frame
                (Decode.field "rail" (Decode.list Decode.string))
                (Decode.field "foot" (Decode.list Decode.string))
                (Decode.field "left" dockOf)
                (Decode.field "right" dockOf)
                (Decode.field "bottom" dockOf)
                (Decode.field "center"
                    (Decode.index 0 Decode.string
                        |> Decode.andThen
                            (\tag ->
                                case tag of
                                    "Tiles" ->
                                        Decode.map Tiled (Decode.index 1 (Decode.list spaceOf))

                                    "Start" ->
                                        Decode.map Started (Decode.index 1 (Decode.list groupOf))

                                    "Home" ->
                                        Decode.index 1 homeOf

                                    "Welcome" ->
                                        Decode.map Welcoming (Decode.index 1 Decode.string)

                                    "Canvas" ->
                                        Decode.map Canvassed (Decode.index 1 Decode.string)

                                    _ ->
                                        Decode.map Opened (Decode.index 1 (Decode.list Widget.refOf))
                            )
                    )
                )

        itemOf index =
            Decode.map4 Item
                (Decode.field "id" Decode.string)
                (Decode.field "side" (Decode.map (\side -> if side == "Trailing" then Trailing else Leading) Decode.string))
                (Decode.field "rank" Decode.int)
                (Decode.field "shows"
                    (tagged
                        |> Decode.andThen
                            (\tag ->
                                case tag of
                                    "Fact" ->
                                        Decode.index 1
                                            (Decode.map4 (\icon text tip run -> Fact { icon = icon, text = text, tip = tip, run = run })
                                                (Decode.field "icon" (Decode.oneOf [ Decode.index 1 Widget.iconOf |> Decode.map Just, Decode.succeed Nothing ]))
                                                (Decode.field "text" Decode.string)
                                                (Decode.field "tip" Decode.string)
                                                (Decode.field "run" (Decode.oneOf [ Decode.index 1 (Widget.actionOf wiring [ key "status", int index, key "shows", int 1, key "run", int 1 ]), Decode.succeed Nothing ]))
                                            )

                                    _ ->
                                        Decode.index 1 Decode.string
                                            |> Decode.map
                                                (\name ->
                                                    Indicator
                                                        (case name of
                                                            "CursorPosition" ->
                                                                CursorPosition

                                                            "FileEncoding" ->
                                                                FileEncoding

                                                            "FileLanguage" ->
                                                                FileLanguage

                                                            "OpenProblems" ->
                                                                OpenProblems

                                                            "CoreConnection" ->
                                                                CoreConnection

                                                            "Workspaces" ->
                                                                Workspaces

                                                            "TileLayout" ->
                                                                TileLayout

                                                            "TileTitle" ->
                                                                TileTitle

                                                            "QueueCount" ->
                                                                QueueCount

                                                            "Commands" ->
                                                                Commands

                                                            _ ->
                                                                NoticeBell
                                                        )
                                                )
                            )
                    )
                )

        headOf index =
            tagged
                |> Decode.andThen
                    (\tag ->
                        case tag of
                            "Menu" ->
                                Decode.index 1
                                    (Decode.map4 (\menu icon text items -> Menu { id = menu, icon = icon, text = text, sections = [ { heading = "", items = items } ] })
                                        (Decode.field "id" Decode.string)
                                        (Decode.field "icon" Widget.iconOf)
                                        (Decode.field "text" Decode.string)
                                        (Decode.field "items"
                                            (indexed
                                                (\item ->
                                                    Decode.map2 Tuple.pair
                                                        (Decode.index 0 Decode.string)
                                                        (Decode.index 1 (Widget.actionOf wiring [ key "header", int index, int 1, key "items", int item, int 1 ]))
                                                )
                                            )
                                        )
                                    )

                            "Sections" ->
                                Decode.index 1
                                    (Decode.map4 (\menu icon text sections -> Menu { id = menu, icon = icon, text = text, sections = sections })
                                        (Decode.field "id" Decode.string)
                                        (Decode.field "icon" Widget.iconOf)
                                        (Decode.field "text" Decode.string)
                                        (Decode.field "sections"
                                            (indexed
                                                (\section ->
                                                    Decode.map2 (\heading items -> { heading = heading, items = items })
                                                        (Decode.field "heading" Decode.string)
                                                        (Decode.field "items"
                                                            (indexed
                                                                (\item ->
                                                                    Decode.map2 Tuple.pair
                                                                        (Decode.index 0 Decode.string)
                                                                        (Decode.index 1 (Widget.actionOf wiring [ key "header", int index, int 1, key "sections", int section, key "items", int item, int 1 ]))
                                                                )
                                                            )
                                                        )
                                                )
                                            )
                                        )
                                    )

                            "Modes" ->
                                Decode.map ModeSwitch (Decode.index 1 (Decode.list Decode.string))

                            "Summon" ->
                                Decode.index 1
                                    (Decode.map3 (\dock icon text -> Summoner { dock = dock, icon = icon, text = text })
                                        (Decode.field "dock" Decode.string)
                                        (Decode.field "icon" Widget.iconOf)
                                        (Decode.field "text" Decode.string)
                                    )

                            "CommandCentre" ->
                                Decode.succeed CommandCentre

                            "LayoutMenu" ->
                                Decode.succeed LayoutMenu

                            "ReviewQueue" ->
                                Decode.succeed ReviewQueue

                            "NoticePanel" ->
                                Decode.succeed NoticePanel

                            _ ->
                                Decode.succeed People
                    )

        whenOf =
            tagged
                |> Decode.andThen
                    (\tag ->
                        case tag of
                            "InLayout" ->
                                Decode.map InLayout (Decode.index 1 Decode.string)

                            "Unless" ->
                                Decode.map Unless (Decode.index 1 (Decode.lazy (\_ -> whenOf)))

                            "AllOf" ->
                                Decode.map AllOf (Decode.index 1 (Decode.list (Decode.lazy (\_ -> whenOf))))

                            "AnyOf" ->
                                Decode.map AnyOf (Decode.index 1 (Decode.list (Decode.lazy (\_ -> whenOf))))

                            _ ->
                                Decode.succeed Always
                    )

        chordOf =
            Decode.map2 Chord
                (Decode.field "key" (Decode.map String.toLower Decode.string))
                (Decode.field "modifiers"
                    (Decode.map (\given -> List.filter (\modifier -> List.member modifier given) [ Leader, Mod, Shift, Alt ])
                        (Decode.list
                            (Decode.string
                                |> Decode.andThen
                                    (\name ->
                                        case name of
                                            "Mod" ->
                                                Decode.succeed Mod

                                            "Shift" ->
                                                Decode.succeed Shift

                                            "Alt" ->
                                                Decode.succeed Alt

                                            "Leader" ->
                                                Decode.succeed Leader

                                            _ ->
                                                Decode.fail name
                                    )
                            )
                        )
                    )
                )

        optional field decode =
            Decode.oneOf [ Decode.field field decode, Decode.succeed [] ]

        bindingOf index =
            Decode.map3 (\chord run when -> Maybe.map (\running -> { chord = chord, run = running, when = when }) run)
                (Decode.field "chord" chordOf)
                (Decode.field "run" (Widget.actionOf wiring [ key "keys", int index, key "run" ]))
                (Decode.field "when" whenOf)

        named =
            Decode.oneOf
                [ Decode.string
                , Decode.map String.fromInt Decode.int
                , Decode.map (String.join " ") (Decode.list (Decode.lazy (\_ -> named)))
                , Decode.succeed ""
                ]

        bound =
            optional "keys" (Decode.list (Decode.map2 Tuple.pair (Decode.field "run" named) (Decode.field "chord" chordOf)))

        leading =
            Decode.map List.head
                (optional "keys"
                    (Decode.map (List.filterMap identity)
                        (Decode.list
                            (Decode.map2
                                (\run chord ->
                                    if run == "Lead" then
                                        Just chord

                                    else
                                        Nothing
                                )
                                (Decode.field "run" (Decode.oneOf [ Decode.string, Decode.succeed "" ]))
                                (Decode.field "chord" chordOf)
                            )
                        )
                    )
                )

        commandOf leader chords index =
            Decode.map4
                (\id title ( raw, run ) when ->
                    Maybe.map
                        (\running ->
                            { id = id
                            , title = title
                            , run = running
                            , keys =
                                Maybe.withDefault ""
                                    (List.head (List.filterMap (\( action, chord ) -> if action == raw && action /= "" then Just (chordText leader chord) else Nothing) chords))
                            , when = when
                            }
                        )
                        run
                )
                (Decode.field "id" Decode.string)
                (Decode.field "title" Decode.string)
                (Decode.field "run" (Decode.map2 Tuple.pair named (Widget.actionOf wiring [ key "commands", int index, key "run" ])))
                (Decode.field "when" whenOf)

        ruleOf index =
            Decode.map2 (\on run -> Maybe.map (\running -> ( on, running )) run)
                (Decode.field "on"
                    (tagged
                        |> Decode.andThen
                            (\tag ->
                                case tag of
                                    "Entered" ->
                                        Decode.map Rules.Entered (Decode.index 1 Decode.string)

                                    "ChangeStaged" ->
                                        Decode.succeed Rules.ChangeStaged

                                    _ ->
                                        Decode.succeed Rules.Started
                            )
                    )
                )
                (Decode.field "run" (Widget.actionOf wiring [ key "rules", int index, key "run" ]))
    in
    Decode.map3 (\made launchers chords -> made launchers chords)
        (Decode.map8
            (\views layouts status header commands keys rules leader launchers chords ->
                { views = views, layouts = layouts, status = status, header = header, commands = commands, keys = keys, rules = rules, leader = leader, launchers = launchers, chords = chords }
            )
        (Decode.field "views" (indexed viewOf))
        (Decode.field "layouts" (Decode.list (Decode.map2 Layout (Decode.field "name" Decode.string) (Decode.field "frame" frameOf))))
        (Decode.field "status" (indexed itemOf))
        (Decode.field "header" (indexed headOf))
        (Decode.map2 Tuple.pair leading bound |> Decode.andThen (\( leader, chords ) -> optional "commands" (Decode.map (List.filterMap identity) (indexed (commandOf leader chords)))))
        (optional "keys" (Decode.map (List.filterMap identity) (indexed bindingOf)))
        (optional "rules" (Decode.map (List.filterMap identity) (indexed ruleOf)))
        leading
        )
        (optional "keys"
            (Decode.map (List.filterMap identity)
                (Decode.list
                    (Decode.map2 (\launcher chord -> Maybe.map (\found -> ( chord, found )) launcher)
                        (Decode.field "run"
                            (Decode.oneOf
                                [ Decode.index 1 Decode.string
                                    |> Decode.map
                                        (\run ->
                                            if run == "ShowStart" then
                                                Just ToStart

                                            else
                                                Nothing
                                        )
                                , Decode.index 1 (Decode.index 0 Decode.string)
                                    |> Decode.andThen
                                        (\run ->
                                            if run == "SwitchApp" then
                                                Decode.map
                                                    (\by ->
                                                        if by < 0 then
                                                            Just PreviousApp

                                                        else
                                                            Just NextApp
                                                    )
                                                    (Decode.index 1 (Decode.index 1 Decode.int))

                                            else
                                                Decode.succeed Nothing
                                        )
                                , Decode.succeed Nothing
                                ]
                            )
                        )
                        (Decode.field "chord" chordOf)
                    )
                )
            )
        )
        bound


chordText : Maybe Chord -> Chord -> String
chordText leader chord =
    (if List.member Leader chord.modifiers then
        Maybe.withDefault "" (Maybe.map (\led -> chordText Nothing led ++ " ") leader)

     else
        ""
    )
        ++ String.concat
        (List.map
            (\modifier ->
                case modifier of
                    Mod ->
                        "⌘"

                    Shift ->
                        "⇧"

                    Alt ->
                        "⌥"

                    Leader ->
                        ""
            )
            chord.modifiers
        )
        ++ (case chord.key of
                " " ->
                    "Space"

                "arrowleft" ->
                    "←"

                "arrowright" ->
                    "→"

                "arrowup" ->
                    "↑"

                "arrowdown" ->
                    "↓"

                "enter" ->
                    "↵"

                "tab" ->
                    "Tab"

                "`" ->
                    "`"

                other ->
                    String.toUpper other
           )


offered : String -> Desktop msg -> { commands : List (Command msg), keys : List (Binding msg) }
offered layout desktop =
    let
        holds when =
            case when of
                Always ->
                    True

                InLayout name ->
                    name == layout

                Unless inner ->
                    not (holds inner)

                AllOf all ->
                    List.all holds all

                AnyOf any ->
                    List.any holds any
    in
    { commands = List.filter (\command -> holds command.when) desktop.commands
    , keys = List.filter (\binding -> holds binding.when) desktop.keys
    }


pressed : Chord -> String -> Desktop msg -> Maybe msg
pressed chord layout desktop =
    List.head (List.filterMap (\binding -> if binding.chord == chord then Just binding.run else Nothing) (offered layout desktop).keys)


gridDecoder : Decode.Decoder Placement.Grid
gridDecoder =
    Decode.index 0 Decode.string
        |> Decode.andThen
            (\tag ->
                let
                    part =
                        Decode.map2 Tuple.pair (Decode.index 0 Decode.int) (Decode.index 1 (Decode.lazy (\_ -> gridDecoder)))
                in
                case tag of
                    "Split" ->
                        Decode.map4 (\axis first second rest -> Placement.Split axis (first :: second :: rest))
                            (Decode.index 1 (Decode.map (\name -> if name == "Down" then Placement.Down else Placement.Across) Decode.string))
                            (Decode.index 2 part)
                            (Decode.index 3 part)
                            (Decode.index 4 (Decode.list part))

                    _ ->
                        Decode.map3 Placement.Stack (Decode.index 1 (Decode.list Decode.string)) (Decode.index 2 Decode.string) (Decode.index 3 (Decode.list Decode.string))
            )


{-| A named layout of the desktop with the person's arrangement on top: where every view stands now.
-}
type alias Scene =
    { layout : Layout, declared : List ( String, String ), placed : Placement.Placed }


scene : String -> Arrangement -> Desktop msg -> Maybe Scene
scene name arrangement desktop =
    Maybe.map
        (\layout ->
            { layout = layout
            , declared = List.map (\each -> ( each.id, each.title )) desktop.views
            , placed =
                Placement.effective (List.map .id desktop.views)
                    (Arrange.placements layout.name arrangement)
                    { left = layout.frame.left.grid, right = layout.frame.right.grid, bottom = layout.frame.bottom.grid }
            }
        )
        (case List.filter (\layout -> layout.name == name) desktop.layouts of
            found :: _ ->
                Just found

            [] ->
                List.head desktop.layouts
        )


docksOf : Placement.Placed -> List ( String, Maybe Placement.Tree )
docksOf placed =
    [ ( "left", placed.left ), ( "right", placed.right ), ( "bottom", placed.bottom ) ]


{-| Where a view stands in a scene: the dock that holds it, its stack's key, and the view the stack shows by default.
-}
type alias Place =
    { dock : String, stack : String, default : String }


placeOf : String -> Scene -> Maybe Place
placeOf viewId current =
    let
        found dockName tree =
            case tree of
                Placement.Stacked stack ->
                    if List.member viewId (stack.before ++ stack.shown :: stack.after) then
                        Just { dock = dockName, stack = stack.key, default = stack.shown }

                    else
                        Nothing

                Placement.Parted split ->
                    List.head (List.filterMap (\( _, part ) -> found dockName part) split.parts)
    in
    List.head (List.filterMap (\( name, tree ) -> Maybe.andThen (found name) tree) (docksOf current.placed))


placedViews : Scene -> List { id : String, title : String, dock : String }
placedViews current =
    List.filterMap
        (\( id, title ) -> Maybe.map (\place -> { id = id, title = title, dock = place.dock }) (placeOf id current))
        current.declared


opening : String -> Desktop msg -> Maybe Widget.Ref
opening viewId desktop =
    List.head
        (List.filterMap
            (\found ->
                case found.shows of
                    Opening ref ->
                        Just ref

                    _ ->
                        Nothing
            )
            (List.filter (\found -> found.id == viewId) desktop.views)
        )


reviewMode : Desktop msg -> Maybe String
reviewMode desktop =
    List.head
        (List.filterMap
            (\layout ->
                case layout.frame.center of
                    Canvassed viewId ->
                        case Maybe.map .shows (List.head (List.filter (\found -> found.id == viewId) desktop.views)) of
                            Just DiffView ->
                                Just layout.name

                            _ ->
                                Nothing

                    _ ->
                        Nothing
            )
            desktop.layouts
        )


picking : String -> String -> List Change
picking stack item =
    case String.split "/" stack of
        dock :: _ :: _ ->
            [ Picked stack item, Picked dock item ]

        _ ->
            [ Picked stack item ]


showing : String -> Scene -> List Change
showing viewId current =
    Maybe.withDefault []
        (Maybe.map
            (\place ->
                picking place.stack viewId
                    ++ Toggled place.dock Shown
                    :: (case ( place.dock, current.layout.frame.center ) of
                            ( "left", Canvassed _ ) ->
                                [ Toggled "code" Shown ]

                            _ ->
                                []
                       )
            )
            (placeOf viewId current)
        )


hiding : String -> Scene -> List Change
hiding viewId current =
    if List.member viewId [ "left", "right", "bottom", "code" ] then
        [ Toggled viewId Hidden ]

    else
        Maybe.withDefault [] (Maybe.map (\place -> [ Toggled place.dock Hidden ]) (placeOf viewId current))


dockVisibility : Scene -> Arrangement -> String -> Visibility
dockVisibility current arrangement dockName =
    let
        layout =
            current.layout
    in
    Maybe.withDefault
        (case dockName of
            "left" ->
                layout.frame.left.shown

            "right" ->
                layout.frame.right.shown

            "code" ->
                Hidden

            _ ->
                layout.frame.bottom.shown
        )
        (Arrange.visibility
            (if dockName == "code" then
                ""

             else
                layout.name
            )
            dockName
            arrangement
        )


tiling : Scene -> Arrangement -> List String -> Maybe Tiling.Tiling
tiling current arrangement documents =
    case current.layout.frame.center of
        Tiled spaces ->
            Just
                (Tiles.effective current.layout.name
                    spaces
                    arrangement
                    (\key ->
                        if String.startsWith "view:" key then
                            List.any (\( id, _ ) -> List.head (String.split "~" (String.dropLeft 5 key)) == Just id) current.declared

                        else
                            List.member key documents
                    )
                )

        _ ->
            Nothing


visible : String -> Scene -> Arrangement -> Visibility
visible viewId current arrangement =
    case current.layout.frame.center of
        Tiled _ ->
            let
                now =
                    Maybe.map Tiling.current (tiling current arrangement [])

                key =
                    "view:" ++ viewId
            in
            case Maybe.map (\found -> ( found.layout, found.focused == Just key, List.member key found.tiles )) now of
                Just ( Tiling.Monocle _ _, True, _ ) ->
                    Shown

                Just ( Tiling.Tiled _ _, _, True ) ->
                    Shown

                _ ->
                    Hidden

        Started _ ->
            Hidden

        Homed _ ->
            Hidden

        Opened _ ->
            docked viewId current arrangement

        Welcoming _ ->
            docked viewId current arrangement

        Canvassed canvas ->
            if canvas == viewId then
                Shown

            else
                docked viewId current arrangement


docked : String -> Scene -> Arrangement -> Visibility
docked viewId current arrangement =
    Maybe.withDefault Hidden
        (Maybe.map
            (\place ->
                case ( dockVisibility current arrangement place.dock, Maybe.withDefault place.default (Arrange.picked current.layout.name place.stack arrangement) == viewId ) of
                    ( Shown, True ) ->
                        Shown

                    _ ->
                        Hidden
            )
            (placeOf viewId current)
        )


toggling : String -> Scene -> Arrangement -> List Change
toggling key current arrangement =
    let
        layout =
            current.layout

        flipped dockName =
            case dockVisibility current arrangement dockName of
                Shown ->
                    [ Toggled dockName Hidden ]

                Hidden ->
                    [ Toggled dockName Shown ]
    in
    if List.member key [ "left", "right", "bottom", "code" ] then
        case ( key, layout.frame.center, dockVisibility current arrangement "code" ) of
            ( "left", Canvassed _, Hidden ) ->
                [ Toggled "code" Shown, Toggled "left" Shown ]

            _ ->
                flipped key

    else
        Maybe.withDefault []
            (Maybe.map
                (\place ->
                    case ( dockVisibility current arrangement place.dock, Maybe.withDefault place.default (Arrange.picked layout.name place.stack arrangement) == key ) of
                        ( Shown, True ) ->
                            [ Toggled place.dock Hidden ]

                        _ ->
                            showing key current
                )
                (placeOf key current)
            )


moving : String -> String -> Scene -> List Change
moving viewId target current =
    let
        dockName =
            Maybe.withDefault target (List.head (String.split "/" target))

        stack =
            if List.member target [ "left", "right", "bottom" ] then
                Maybe.withDefault target
                    (List.head (Placement.stackKeys (Maybe.andThen Tuple.second (List.head (List.filter (\( name, _ ) -> name == target) (docksOf current.placed))))))

            else
                target
    in
    Placed viewId (Placement.InStack stack 999) :: picking stack viewId ++ [ Toggled dockName Shown ]


floating : String -> List Change
floating viewId =
    [ Placed viewId (Placement.Floating { x = 96, y = 64, width = 420, height = 360 }) ]


zooming : FramePane -> Scene -> Arrangement -> List Change
zooming pane current arrangement =
    if Arrange.maximized current.layout.name arrangement == Just pane then
        [ Restored ]

    else
        [ Maximized pane ]


saved : Scene -> Arrangement -> List Widget.Ref -> Encode.Value
saved current arrangement center =
    let
        reference ref =
            case ref of
                Widget.FileRef path ->
                    Encode.list identity [ Encode.string "File", Encode.string path ]

                Widget.LineRef path line ->
                    Encode.list identity [ Encode.string "Line", Encode.string path, Encode.int line ]

                Widget.ReviewRef diff ->
                    Encode.list identity [ Encode.string "Review", Encode.string diff ]

                Widget.HostedRef widget ->
                    Encode.list identity [ Encode.string "Hosted", Encode.string widget ]

                Widget.BoardRef ->
                    Encode.string "AgentsBoard"

                Widget.GalleryRef ->
                    Encode.string "Gallery"

                Widget.ProjectsRef ->
                    Encode.string "Projects"

                Widget.StoreRef ->
                    Encode.string "Store"

                Widget.NewestReviewRef ->
                    Encode.string "NewestReview"

                Widget.ThreadRef thread ->
                    Encode.list identity [ Encode.string "Thread", Encode.string thread ]

        pin key =
            let
                tagged tag rest =
                    Just (Encode.list identity [ Encode.string tag, Encode.string (String.dropLeft (String.length rest) key) ])
            in
            if String.startsWith "view:" key then
                tagged "ViewPin" "view:"

            else if String.startsWith "command:" key then
                tagged "CommandPin" "command:"

            else if String.startsWith "agent:" key then
                tagged "AgentPin" "agent:"

            else if String.startsWith "thread:" key then
                tagged "ThreadPin" "thread:"

            else if String.startsWith "integration:" key then
                tagged "IntegrationPin" "integration:"

            else
                Maybe.map (\ref -> Encode.list identity [ Encode.string "DocumentPin", reference ref ]) (Tiles.reference key)

        tiled tiles =
            Encode.list identity
                (List.filterMap
                    (\tile ->
                        Maybe.map
                            (\pinned ->
                                Encode.object
                                    [ ( "pin", pinned )
                                    , ( "size"
                                      , Encode.string
                                            (case tile.size of
                                                Mosaic.Small ->
                                                    "Small"

                                                Mosaic.Medium ->
                                                    "Medium"

                                                Mosaic.Wide ->
                                                    "Wide"

                                                Mosaic.Large ->
                                                    "Large"
                                            )
                                      )
                                    ]
                            )
                            (pin tile.key)
                    )
                    tiles
                )

        name =
            current.layout.name

        frame =
            current.layout.frame

        placed =
            Placement.effective (List.map Tuple.first current.declared)
                (List.filter
                    (\( _, place ) ->
                        case place of
                            Placement.InStack _ _ ->
                                True

                            Placement.Floating _ ->
                                False
                    )
                    (Arrange.placements name arrangement)
                )
                { left = frame.left.grid, right = frame.right.grid, bottom = frame.bottom.grid }

        strings =
            Encode.list Encode.string

        tree found =
            let
                grid frozen =
                    case frozen of
                        Placement.Stack before front after ->
                            Encode.list identity [ Encode.string "Stack", strings before, Encode.string front, strings after ]

                        Placement.Split axis parts ->
                            let
                                part ( weight, inner ) =
                                    Encode.list identity [ Encode.int weight, grid inner ]
                            in
                            case parts of
                                first :: second :: rest ->
                                    Encode.list identity
                                        [ Encode.string "Split"
                                        , Encode.string
                                            (case axis of
                                                Placement.Across ->
                                                    "Across"

                                                Placement.Down ->
                                                    "Down"
                                            )
                                        , part first
                                        , part second
                                        , Encode.list part rest
                                        ]

                                _ ->
                                    Maybe.withDefault Encode.null (Maybe.map (\( _, only ) -> grid only) (List.head parts))
            in
            grid (Placement.frozen (\stack -> Arrange.picked name stack arrangement) (\split index -> Arrange.size name split (String.fromInt index) arrangement) found)

        dock dockName split declared placedTree =
            Encode.object
                [ ( "grid", Maybe.withDefault (Encode.string "Nothing") (Maybe.map (\found -> Encode.list identity [ Encode.string "Just", tree found ]) placedTree) )
                , ( "size", Encode.int (Maybe.withDefault declared.size (Arrange.size name split dockName arrangement)) )
                , ( "shown"
                  , Encode.string
                        (case Maybe.withDefault declared.shown (Arrange.visibility name dockName arrangement) of
                            Shown ->
                                "Shown"

                            Hidden ->
                                "Hidden"
                        )
                  )
                ]
    in
    Encode.object
        [ ( "rail", strings frame.rail )
        , ( "foot", strings frame.foot )
        , ( "left", dock "left" "frame" frame.left placed.left )
        , ( "right", dock "right" "frame" frame.right placed.right )
        , ( "bottom", dock "bottom" "center" frame.bottom placed.bottom )
        , ( "center"
          , case frame.center of
                Opened _ ->
                    Encode.list identity [ Encode.string "Documents", Encode.list reference center ]

                Welcoming welcome ->
                    Encode.list identity [ Encode.string "Welcome", Encode.string welcome ]

                Canvassed canvas ->
                    Encode.list identity [ Encode.string "Canvas", Encode.string canvas ]

                Started declared ->
                    Encode.list identity
                        [ Encode.string "Start"
                        , Encode.list
                            (\group -> Encode.object [ ( "name", Encode.string group.name ), ( "tiles", tiled group.tiles ) ])
                            (Mosaic.groups (Maybe.withDefault (Mosaic.make declared) (Arrange.started name arrangement)))
                        ]

                Homed _ ->
                    let
                        placed =
                            Maybe.withDefault { dock = [], pages = [] } (home current arrangement)
                    in
                    Encode.list identity
                        [ Encode.string "Home"
                        , Encode.object
                            [ ( "dock", Encode.list identity (List.filterMap pin placed.dock) )
                            , ( "pages", Encode.list (\page -> Encode.list identity [ Encode.string "Page", tiled (Springboard.tiles page) ]) placed.pages )
                            ]
                        ]

                Tiled spaces ->
                    Encode.list identity
                        [ Encode.string "Tiles"
                        , Encode.list identity
                            (List.map2
                                (\declared space ->
                                    let
                                        ( zoom, tiler, axis ) =
                                            case space.layout of
                                                Tiling.Tiled laid along ->
                                                    ( "Tiled", laid, along )

                                                Tiling.Monocle laid along ->
                                                    ( "Monocle", laid, along )
                                    in
                                    Encode.object
                                        [ ( "name", Encode.string declared.name )
                                        , ( "tiling"
                                          , Encode.list Encode.string
                                                [ zoom
                                                , case tiler of
                                                    Tiling.Dwindle ->
                                                        "Dwindle"

                                                    Tiling.Master ->
                                                        "Master"

                                                    Tiling.Even ->
                                                        "Even"
                                                , case axis of
                                                    Tiling.Across ->
                                                        "Across"

                                                    Tiling.Down ->
                                                        "Down"
                                                ]
                                          )
                                        , ( "tiles"
                                          , Encode.list identity
                                                (List.filterMap
                                                    (\key ->
                                                        if String.startsWith "view:" key then
                                                            Maybe.map (\viewId -> Encode.list identity [ Encode.string "ViewTile", Encode.string viewId ]) (List.head (String.split "~" (String.dropLeft 5 key)))

                                                        else
                                                            Maybe.map (\ref -> Encode.list identity [ Encode.string "DocumentTile", reference ref ]) (Tiles.reference key)
                                                    )
                                                    space.tiles
                                                )
                                          )
                                        , ( "takes"
                                          , Encode.list
                                                (\kind ->
                                                    Encode.string
                                                        (case kind of
                                                            Tiles.Files ->
                                                                "Files"

                                                            Tiles.Reviews ->
                                                                "Reviews"

                                                            Tiles.Screens ->
                                                                "Screens"

                                                            Tiles.Places ->
                                                                "Places"
                                                        )
                                                )
                                                declared.takes
                                          )
                                        ]
                                )
                                (spaces ++ List.repeat (9 - List.length spaces) { name = "", layout = Tiling.Tiled Tiling.Dwindle Tiling.Across, tiles = [], refs = [], takes = [] })
                                (Tiling.spaces (Tiles.effective name spaces arrangement (\_ -> True)))
                            )
                        ]
          )
        ]



view : Handlers msg -> Parts msg -> Arrangement -> Scene -> Desktop msg -> Html msg
view handlers parts arrangement current desktop =
    let
        layout =
            current.layout

        frame =
            layout.frame

        regionStack tree =
            case tree of
                Placement.Stacked stack ->
                    Just stack

                Placement.Parted split ->
                    List.head (List.filterMap (\( _, part ) -> regionStack part) split.parts)

        docked =
            List.filterMap
                (\( pane, dockName, ( dock, tree ) ) ->
                    case ( shownOf dockName dock, tree ) of
                        ( Shown, Just found ) ->
                            Just
                                (Maybe.withDefault { pane = pane, title = dockName, glyph = "application" }
                                    (Maybe.map (\each -> { pane = pane, title = each.title, glyph = Widget.iconName each.icon })
                                        (Maybe.andThen (\stack -> viewOf (pickOf stack.key (stack.before ++ stack.shown :: stack.after) stack.shown)) (regionStack found))
                                    )
                                )

                        _ ->
                            Nothing
                )

        regions =
            docked [ ( LeftPane, "left", ( frame.left, current.placed.left ) ) ]
                ++ Maybe.withDefault { pane = EditorsPane, title = "Code", glyph = "code" } (Maybe.map (\each -> { pane = EditorsPane, title = each.title, glyph = Widget.iconName each.icon }) canvasView)
                :: docked [ ( BottomPane, "bottom", ( frame.bottom, current.placed.bottom ) ), ( RightPane, "right", ( frame.right, current.placed.right ) ) ]

        zoomed =
            case parts.span of
                Narrow front ->
                    if List.any (\region -> region.pane == front) regions then
                        Just front

                    else
                        Just EditorsPane

                Wide ->
                    Arrange.maximized layout.name arrangement

        paneKey pane =
            case pane of
                LeftPane ->
                    "left"

                RightPane ->
                    "right"

                BottomPane ->
                    "bottom"

                EditorsPane ->
                    "editors"

        fronts =
            case ( parts.span, zoomed ) of
                ( Narrow _, Just front ) ->
                    Just
                        (Ui.Ide.front
                            { picked = paneKey front
                            , regions = List.map (\region -> { key = paneKey region.pane, label = region.title }) regions
                            , onPick =
                                \value ->
                                    handlers.front
                                        (Maybe.withDefault EditorsPane
                                            (List.head
                                                (List.filterMap
                                                    (\region ->
                                                        if paneKey region.pane == value then
                                                            Just region.pane

                                                        else
                                                            Nothing
                                                    )
                                                    regions
                                                )
                                            )
                                        )
                            }
                        )

                _ ->
                    Nothing

        arrange =
            handlers.arrange

        viewOf viewId =
            List.head (List.filter (\found -> found.id == viewId) desktop.views)

        shownOf name dock =
            Maybe.withDefault dock.shown (Arrange.visibility layout.name name arrangement)

        pickOf host members fallback =
            Maybe.withDefault fallback
                (List.head
                    (List.filter (\found -> List.member found members)
                        (List.filterMap identity
                            [ case String.split "/" host of
                                dock :: _ :: _ ->
                                    Arrange.picked layout.name dock arrangement

                                _ ->
                                    Nothing
                            , Arrange.picked layout.name host arrangement
                            ]
                        )
                    )
                )

        leftShown =
            case shownOf "left" frame.left of
                Shown ->
                    Maybe.map (\stack -> pickOf stack.key (stack.before ++ stack.shown :: stack.after) stack.shown) (Maybe.andThen (Placement.holding frame.rail) current.placed.left)

                Hidden ->
                    Nothing

        lifted widget =
            case Widget.peek widget of
                Widget.Screen screen ->
                    lifted screen.body

                Widget.Stack Widget.Column ((Widget.PaneBar actions) :: _) ->
                    ( actions, Widget.afterFirst widget )

                Widget.Stack Widget.Column ((Widget.PageHeader header) :: rest) ->
                    ( []
                    , Widget.Keyed
                        ((if String.isEmpty header.subtitle then
                            []

                          else
                            [ ( "subtitle", Widget.Text Widget.Muted header.subtitle ) ]
                         )
                            ++ (if List.isEmpty header.actions then
                                    []

                                else
                                    [ ( "actions", Widget.Stack Widget.Row header.actions ) ]
                               )
                            ++ List.indexedMap (\at part -> ( "part-" ++ String.fromInt at, part )) rest
                        )
                    )

                Widget.Stack Widget.Column ((Widget.Label _) :: _) ->
                    ( [], Widget.afterFirst widget )

                other ->
                    ( [], other )

        content found =
            case found.shows of
                Drawn widget ->
                    lifted widget

                Named name ->
                    Maybe.withDefault ( [], Widget.Skeleton 4 )
                        (Maybe.map lifted (parts.widget name))

                Evidence ->
                    ( [], Widget.Native parts.evidence )

                BoardView ->
                    ( [], Widget.Native parts.board )

                ThreadsView ->
                    ( [], Widget.Native parts.threads )

                OutlineView ->
                    ( [], Widget.Native parts.outline )

                ProblemsView ->
                    ( [], Widget.Native parts.diagnostics )

                HintsView ->
                    ( [], Widget.Native (hints ()) )

                DiffView ->
                    ( [], Widget.Native parts.diff )

                Opening _ ->
                    ( [], Widget.Native (Html.text "") )

        leaderCommands () =
            Maybe.withDefault []
                (Maybe.map
                    (\leader ->
                        List.filter (\command -> String.startsWith (chordText Nothing leader ++ " ") command.keys) (offered layout.name desktop).commands
                    )
                    desktop.leader
                )

        chips keys =
            Html.span [ class "wb-keys" ]
                (List.concatMap
                    (\chord ->
                        let
                            modifiers =
                                List.filter (\glyph -> List.member glyph [ "⌘", "⇧", "⌥" ]) (List.map String.fromChar (String.toList chord))
                        in
                        List.map (\key -> Html.kbd [ class "wb-key cds--type-label-01" ] [ Html.text key ])
                            (modifiers ++ List.filter (\rest -> not (String.isEmpty rest)) [ String.dropLeft (List.length modifiers) chord ])
                    )
                    (String.words keys)
                )

        hints () =
            let
                led =
                    Maybe.withDefault "" (Maybe.map (\leader -> chordText Nothing leader ++ " ") desktop.leader)

                row ( name, keys ) =
                    Html.div [ class "wb-watermark-row" ] [ Html.span [ class "cds--type-body-compact-01" ] [ Html.text name ], chips keys ]
            in
            Html.div [ class "wb-hints", attribute "data-hints" "" ]
                [ Html.div [ class "wb-watermark-list" ]
                    (List.map row [ ( "Find a file", "⌘P" ), ( "Run a command", "⇧⌘P" ), ( "Give the agents a goal", "⌘I" ), ( "Every key, to search", "⌘/" ) ]
                        ++ (if String.isEmpty led then
                                []

                            else
                                [ Html.p [ class "wb-hints-leader cds--type-label-01" ] [ Html.text "After the leader", chips (String.trim led) ] ]
                           )
                        ++ List.map
                        (\( name, keys ) ->
                            row
                                ( name
                                , if not (String.isEmpty led) && String.startsWith led keys then
                                    String.dropLeft (String.length led) keys

                                  else
                                    keys
                                )
                        )
                        (List.foldl
                                (\command found ->
                                    let
                                        words =
                                            String.words command.title

                                        last =
                                            Maybe.withDefault "" (List.head (List.reverse words))

                                        stem =
                                            String.join " " (List.reverse (List.drop 1 (List.reverse words)))

                                        family =
                                            if String.toInt last /= Nothing then
                                                Just ( stem ++ " 1–9", String.dropRight 1 command.keys ++ "1–9" )

                                            else if List.member last [ "left", "down", "up", "right" ] then
                                                Just ( stem, command.keys )

                                            else
                                                Nothing
                                    in
                                    case family of
                                        Just ( title, keys ) ->
                                            if List.any (\( known, _ ) -> known == title) found then
                                                List.map
                                                    (\( known, had ) ->
                                                        if known == title && not (String.endsWith "1–9" keys) then
                                                            ( known, had ++ " " ++ Maybe.withDefault "" (List.head (List.reverse (String.words keys))) )

                                                        else
                                                            ( known, had )
                                                    )
                                                    found

                                            else
                                                found ++ [ ( title, keys ) ]

                                        Nothing ->
                                            found ++ [ ( command.title, command.keys ) ]
                                )
                                []
                                (leaderCommands ())
                        )
                    )
                ]

        tiledNow =
            Maybe.andThen
                (\found ->
                    case frame.center of
                        Tiled spaces ->
                            Just ( found, spaces )

                        _ ->
                            Nothing
                )
                parts.tiled

        tileView key =
            if String.startsWith "view:" key then
                let
                    named =
                        String.split "~" (String.dropLeft 5 key)
                in
                Maybe.andThen
                    (\viewId ->
                        Maybe.map
                            (\each ->
                                { title = each.title ++ Maybe.withDefault "" (Maybe.map (\instance -> " " ++ instance) (List.head (List.drop 1 named)))
                                , icon = Widget.iconName each.icon
                                , detail = ""
                                , mark = Tiles.Clean
                                , actions = List.map Widget.view (Tuple.first (content each))
                                }
                            )
                            (viewOf viewId)
                    )
                    (List.head named)

            else
                Maybe.andThen (\( found, _ ) -> found.documents key) tiledNow

        tileSurfaces =
            Maybe.withDefault []
                (Maybe.map
                    (\( found, _ ) ->
                        let
                            now =
                                Tiling.current found.tiling

                            shown =
                                case ( found.form, now.layout ) of
                                    ( Tiles.Wide, Tiling.Tiled _ _ ) ->
                                        now.tiles

                                    _ ->
                                        Maybe.withDefault [] (Maybe.map List.singleton now.focused)
                        in
                        List.filterMap
                            (\key ->
                                Maybe.andThen
                                    (\viewId ->
                                        Maybe.map
                                            (\each ->
                                                ( key
                                                , Html.div [ class "wb-view wb-surface wb-tile-surface", attribute "data-view" each.id, attribute "data-surface" key, attribute "role" "region", attribute "aria-label" each.title ]
                                                    (if List.member key shown then
                                                        body each

                                                     else
                                                        [ Widget.view (Tuple.second (content each)) ]
                                                    )
                                                )
                                            )
                                            (viewOf viewId)
                                    )
                                    (if String.startsWith "view:" key then
                                        List.head (String.split "~" (String.dropLeft 5 key))

                                     else
                                        Nothing
                                    )
                            )
                            (List.concatMap .tiles (Tiling.spaces found.tiling))
                    )
                    tiledNow
                )

        welcome viewId =
            Html.div [ class "wb-welcome", attribute "data-welcome" viewId ]
                (Maybe.withDefault []
                    (Maybe.andThen
                        (\each ->
                            case each.shows of
                                Named name ->
                                    Just (Widget.surface name :: Maybe.withDefault [] (Maybe.map (\widget -> [ Widget.view widget ]) (parts.widget name)))

                                _ ->
                                    Just [ Widget.view (Tuple.second (content each)) ]
                        )
                        (viewOf viewId)
                    )
                )

        centre =
            case ( frame.center, parts.opened ) of
                ( Welcoming viewId, 0 ) ->
                    welcome viewId

                ( Canvassed _, _ ) ->
                    Html.div [ class "wb-canvas", attribute "data-canvas" "" ]
                        [ parts.notice
                        , Html.node "x-slot" [ attribute "surface" "canvas", class "wb-slot wb-canvas-slot" ] []
                        , keyLine
                        ]

                _ ->
                    documentsOrTiles

        keyLine =
            let
                hint raw label =
                    Maybe.map (\keys -> Html.span [ class "wb-canvas-key", attribute "data-key" raw ] [ chips keys, Html.span [] [ Html.text label ] ]) (chordFor raw)
            in
            Html.div [ class "wb-canvas-keys cds--type-label-01", attribute "aria-hidden" "true" ]
                (List.filterMap identity
                    [ hint "Toggle code" "Code"
                    , hint "Toggle bottom" "Panel"
                    , Just (Html.span [ class "wb-canvas-key", attribute "data-key" "keymap" ] [ chips "⌘/", Html.span [] [ Html.text "All keys" ] ])
                    ]
                )

        modeNames =
            List.concatMap
                (\head_ ->
                    case head_ of
                        ModeSwitch modes ->
                            modes

                        _ ->
                            []
                )
                desktop.header

        chordFor raw =
            List.head (List.filterMap (\( action, chord ) -> if action == raw then Just (chordText desktop.leader chord) else Nothing) desktop.chords)

        canvasView =
            case frame.center of
                Canvassed viewId ->
                    viewOf viewId

                _ ->
                    Nothing

        canvasShown =
            case frame.center of
                Canvassed _ ->
                    dockVisibility current arrangement "code"

                _ ->
                    Shown

        codeShown =
            case ( parts.tabs, ( parts.span, zoomed ) ) of
                ( 0, _ ) ->
                    Hidden

                ( _, ( Narrow _, Just EditorsPane ) ) ->
                    canvasShown

                ( _, ( Narrow _, _ ) ) ->
                    Hidden

                ( _, ( Wide, _ ) ) ->
                    canvasShown

        documentsOrTiles =
            Maybe.withDefault parts.editors
                (Maybe.map
                    (\( found, spaces ) ->
                        let
                            now =
                                Tiling.current found.tiling
                        in
                        Tiles.view { event = handlers.tiles, resized = \splitKey panes -> arrange [ Resized splitKey panes ] }
                            { tiling = found.tiling
                            , tile = tileView
                            , kept = \splitKey -> Arrange.kept layout.name splitKey arrangement
                            , form = found.form
                            , name = layout.name
                            , empty =
                                Html.div [ class "wb-tiles-empty" ]
                                    [ Html.p [ class "cds--type-heading-compact-01" ]
                                        [ Html.text
                                            ("Workspace "
                                                ++ String.fromInt now.number
                                                ++ Maybe.withDefault "" (Maybe.map (\space -> " · " ++ space.name) (List.head (List.drop (now.number - 1) spaces)))
                                                ++ " is empty"
                                            )
                                        ]
                                    , hints ()
                                    ]
                            }
                    )
                    tiledNow
                )

        whichKey =
            case Maybe.map (\( found, _ ) -> found.session.leading) tiledNow of
                Just Tiles.Armed ->
                    Html.div [ class "wb-which-key", attribute "role" "dialog", attribute "aria-label" "Leader keys" ]
                        (Html.p [ class "cds--type-label-01 wb-which-key-title" ] [ Html.text (Maybe.withDefault "" (Maybe.map (\leader -> chordText Nothing leader) desktop.leader) ++ " then") ]
                            :: List.map
                                (\command ->
                                    Html.div [ class "wb-which-key-row" ]
                                        [ chips (String.join " " (List.drop 1 (String.words command.keys))), Html.span [ class "cds--type-label-01" ] [ Html.text command.title ] ]
                                )
                                (leaderCommands ())
                        )

                _ ->
                    Html.text ""

        leaderElement =
            Maybe.withDefault (Html.text "")
                (Maybe.map
                    (\leader ->
                        let
                            chordValue chord =
                                Encode.object
                                    [ ( "key", Encode.string chord.key )
                                    , ( "mod", Encode.bool (List.member Mod chord.modifiers) )
                                    , ( "shift", Encode.bool (List.member Shift chord.modifiers) )
                                    , ( "alt", Encode.bool (List.member Alt chord.modifiers) )
                                    ]
                        in
                        Html.node "x-leader"
                            [ property "chord" (chordValue leader)
                            , property "repeating" (Encode.list Encode.string [ "arrowleft", "arrowright", "arrowup", "arrowdown" ])
                            , Html.Events.on "leader-armed" (Decode.succeed (handlers.tiles Tiles.LeaderPressed))
                            , Html.Events.on "leader-done" (Decode.succeed (handlers.tiles Tiles.LeaderDone))
                            , Html.Events.on "leader-key"
                                (Decode.map2 (\key modifiers -> handlers.tiles (Tiles.LeaderKey key modifiers))
                                    (Decode.at [ "detail", "key" ] Decode.string)
                                    (Decode.at [ "detail", "modifiers" ] (Decode.list Decode.string))
                                )
                            ]
                            []
                    )
                    desktop.leader
                )

        sizes text =
            List.filterMap
                (\pair ->
                    case String.split "=" pair of
                        [ pane, size ] ->
                            Maybe.map (\pixels -> ( pane, pixels )) (String.toInt size)

                        _ ->
                            Nothing
                )
                (String.split "," text)

        splitter splitKey axis wanted =
            let
                panes =
                    case parts.span of
                        Narrow _ ->
                            List.map (\pane -> { pane | least = 0, most = Nothing }) wanted

                        Wide ->
                            wanted
            in
            Html.Keyed.node "x-split"
                [ class ("wb-split wb-split-" ++ splitKey)
                , property "layout"
                    (Encode.object
                        [ ( "key", Encode.string splitKey )
                        , ( "axis"
                          , Encode.string
                                (case axis of
                                    Widget.Across ->
                                        "across"

                                    Widget.Down ->
                                        "down"
                                )
                          )
                        , ( "panes"
                          , Encode.list
                                (\pane ->
                                    Encode.object
                                        [ ( "key", Encode.string pane.key )
                                        , ( "least", Encode.int pane.least )
                                        , ( "most", Maybe.withDefault Encode.null (Maybe.map Encode.int pane.most) )
                                        , pane.extent
                                        , ( "fold"
                                          , Encode.string
                                                (case pane.shown of
                                                    Shown ->
                                                        "open"

                                                    Hidden ->
                                                        "shut"
                                                )
                                          )
                                        ]
                                )
                                panes
                          )
                        , ( "kept", Arrange.kept layout.name splitKey arrangement )
                        ]
                    )
                , Html.Events.on "split-resized"
                    (Decode.at [ "detail", "key" ] Decode.string
                        |> Decode.andThen
                            (\key ->
                                if key == splitKey then
                                    Decode.map (\text -> arrange [ Resized splitKey (sizes text) ]) (Decode.at [ "detail", "sizes" ] Decode.string)

                                else
                                    Decode.fail "an inner split's"
                            )
                    )
                ]
                (List.map (\pane -> ( pane.key, Html.div
                            [ class "wb-pane"
                            , attribute "slot" ("pane-" ++ pane.key)
                            , attribute "data-pane" pane.key
                            , attribute "data-fold"
                                (case pane.shown of
                                    Shown ->
                                        "open"

                                    Hidden ->
                                        "shut"
                                )
                            ]
                            [ pane.body ] )) panes)

        closer dockName label =
            Html.node "cds-icon-button"
                [ attribute "kind" "ghost", attribute "size" "sm", attribute "align" "bottom-right", attribute "data-dock-close" dockName, Html.Events.onClick (arrange [ Toggled dockName Hidden ]) ]
                [ Widget.icon "close" [ attribute "slot" "icon" ], Html.span [ attribute "slot" "tooltip-content" ] [ Html.text label ] ]

        paneOf dockName =
            case dockName of
                "left" ->
                    LeftPane

                "right" ->
                    RightPane

                _ ->
                    BottomPane

        dockTitle dockName =
            case dockName of
                "left" ->
                    "the left dock"

                "right" ->
                    "the right dock"

                _ ->
                    "the bottom panel"

        menu dockName viewId entries =
            Html.node "cds-overflow-menu"
                [ attribute "enable-v12-overflowmenu" "", attribute "kind" "ghost", attribute "label" "View actions", attribute "size" "sm", attribute "align" "bottom-right", attribute "data-view-menu" viewId ]
                [ Widget.icon "overflow-menu--horizontal" [ attribute "slot" "icon" ]
                , Html.node "cds-menu"
                    []
                    ((if List.isEmpty entries then
                        []

                      else
                        entries ++ [ Html.node "cds-menu-item-divider" [] [] ]
                     )
                        ++ List.map
                        (\( label, changes ) -> Html.node "cds-menu-item" [ attribute "label" label, attribute "data-action" label, Html.Events.onClick (arrange changes) ] [])
                        (List.filterMap
                            (\other ->
                                if other == dockName then
                                    Nothing

                                else
                                    Just ( "Move to " ++ dockTitle other, moving viewId other current )
                            )
                            [ "left", "right", "bottom" ]
                            ++ ( "Float", floating viewId )
                            :: ( case zoomed of
                                    Just _ ->
                                        "Restore"

                                    Nothing ->
                                        "Maximize"
                               , zooming (paneOf dockName) current arrangement
                               )
                            :: (case Arrange.placed layout.name viewId arrangement of
                                    Just _ ->
                                        [ ( "Reset location", [ Unplaced viewId ] ) ]

                                    Nothing ->
                                        []
                               )
                        )
                    )
                ]

        body each =
            case each.shows of
                Named name ->
                    [ Widget.surface name, Widget.view (Tuple.second (content each)) ]

                _ ->
                    [ Widget.view (Tuple.second (content each)) ]

        stacked dockName stackKey tabbed members chosen =
            let
                found =
                    List.filterMap viewOf members

                ( entries, actions ) =
                    List.foldr
                        (\action ( menus, plain ) ->
                            Maybe.withDefault ( menus, action :: plain ) (Maybe.map (\items -> ( items ++ menus, plain )) (Widget.menuEntries action))
                        )
                        ( [], [] )
                        (Maybe.withDefault [] (Maybe.map (\each -> Tuple.first (content each)) (viewOf chosen)))

                placed =
                    { drop = stackKey, surface = "view:" ++ chosen, onZoom = arrange (zooming (paneOf dockName) current arrangement) }
            in
            case tabbed of
                Tabbed ->
                    Ui.Ide.stack placed
                        (Ui.Ide.tabbed
                            { picked = chosen
                            , tabs =
                                List.map
                                    (\each ->
                                        { value = each.id
                                        , label =
                                            case each.mark of
                                                Counted count ->
                                                    each.title ++ " · " ++ String.fromInt count

                                                _ ->
                                                    each.title
                                        }
                                    )
                                    found
                            , onPick = \item -> arrange (picking stackKey item)
                            }
                        )
                        (List.map Widget.view actions ++ [ menu dockName chosen entries, closer dockName "Close the panel" ])

                Titled ->
                    Ui.Ide.stack placed
                        (Ui.Ide.titled { title = Maybe.withDefault "" (Maybe.map .title (viewOf chosen)), drag = chosen })
                        (List.map Widget.view actions
                            ++ menu dockName chosen entries
                            :: (if dockName == "right" then
                                    [ closer dockName "Hide the pane" ]

                                else
                                    []
                               )
                        )

        gridView dockName tabbed tree =
            case tree of
                Placement.Stacked stack ->
                    stacked dockName stack.key tabbed (stack.before ++ stack.shown :: stack.after) (pickOf stack.key (stack.before ++ stack.shown :: stack.after) stack.shown)

                Placement.Parted split ->
                    splitter split.key
                        (case split.axis of
                            Placement.Across ->
                                Widget.Across

                            Placement.Down ->
                                Widget.Down
                        )
                        (List.indexedMap
                            (\index ( weight, inner ) ->
                                { key = String.fromInt index
                                , least = 96
                                , most = Nothing
                                , extent = ( "share", Encode.int (max 1 weight) )
                                , shown = Shown
                                , body = gridView dockName Titled inner
                                }
                            )
                            split.parts
                        )

        chosenViews tree =
            case tree of
                Placement.Stacked stack ->
                    [ pickOf stack.key (stack.before ++ stack.shown :: stack.after) stack.shown ]

                Placement.Parted split ->
                    List.concatMap (\( _, inner ) -> chosenViews inner) split.parts

        surfaces =
            List.filterMap
                (\( viewId, ( landmark, layer ) ) ->
                    Maybe.map
                        (\each ->
                            ( "view:" ++ each.id
                            , Html.div
                                [ class
                                    (if List.any (\( floated, _ ) -> floated == each.id) current.placed.floating then
                                        "wb-view wb-surface wb-surface-floating"

                                     else
                                        "wb-view wb-surface" ++ layer
                                    )
                                , attribute "data-view" each.id
                                , attribute "data-surface" ("view:" ++ each.id)
                                , attribute "role" landmark
                                , attribute "aria-label" each.title
                                ]
                                (body each)
                            )
                        )
                        (viewOf viewId)
                )
                (List.concatMap
                    (\( dockName, tree ) ->
                        List.map
                            (\viewId ->
                                ( viewId
                                , if dockName == "bottom" then
                                    ( "region", "" )

                                  else
                                    ( "complementary", " cds--layer-two" )
                                )
                            )
                            (Maybe.withDefault [] (Maybe.map chosenViews tree))
                    )
                    (docksOf current.placed)
                    ++ List.map (\( viewId, _ ) -> ( viewId, ( "region", "" ) )) current.placed.floating
                )
                ++ tileSurfaces
                ++ Maybe.withDefault []
                    (Maybe.map
                        (\each ->
                            [ ( "canvas"
                              , Html.div [ class "wb-view wb-surface wb-canvas-surface", id "canvas", attribute "tabindex" "-1", attribute "data-view" each.id, attribute "data-surface" "canvas", attribute "data-flip" "" ]
                                    (body each)
                              )
                            ]
                        )
                        canvasView
                    )

        floats =
            Html.Keyed.node "div"
                [ class "wb-floats" ]
                (List.filterMap
                    (\( viewId, rect ) ->
                        Maybe.map
                            (\each ->
                                ( each.id
                                , Html.node "x-float"
                                    [ class "wb-float"
                                    , attribute "data-view" each.id
                                    , property "rect" (Encode.object [ ( "x", Encode.int rect.x ), ( "y", Encode.int rect.y ), ( "width", Encode.int rect.width ), ( "height", Encode.int rect.height ) ])
                                    , Html.Events.on "float-moved"
                                        (Decode.map4 (\x y width height -> arrange [ Placed each.id (Placement.Floating { x = x, y = y, width = width, height = height }) ])
                                            (Decode.at [ "detail", "x" ] Decode.int)
                                            (Decode.at [ "detail", "y" ] Decode.int)
                                            (Decode.at [ "detail", "width" ] Decode.int)
                                            (Decode.at [ "detail", "height" ] Decode.int)
                                        )
                                    ]
                                    [ Html.node "cds-contained-list"
                                        [ attribute "label" each.title, attribute "kind" "on-page", attribute "size" "sm", attribute "data-float-handle" "" ]
                                        [ Html.div [ attribute "slot" "action", class "cds--stack-horizontal" ]
                                            (List.map Widget.view (Tuple.first (content each))
                                                ++ [ Html.node "cds-icon-button"
                                                        [ attribute "kind" "ghost", attribute "size" "sm", attribute "align" "bottom-right", attribute "data-float-dock" "", Html.Events.onClick (arrange [ Unplaced each.id ]) ]
                                                        [ Widget.icon "open-panel--left" [ attribute "slot" "icon" ], Html.span [ attribute "slot" "tooltip-content" ] [ Html.text "Dock it again" ] ]
                                                   ]
                                            )
                                        ]
                                    , Html.node "x-slot" [ attribute "surface" ("view:" ++ each.id), class "wb-slot" ] []
                                    , Html.div [ class "wb-float-grip", attribute "data-float-grip" "", attribute "aria-hidden" "true" ] []
                                    ]
                                )
                            )
                            (viewOf viewId)
                    )
                    current.placed.floating
                )

        zones =
            Html.div [ class "wb-drop-zones", attribute "aria-hidden" "true" ]
                (List.map (\dockName -> Html.div [ class ("wb-drop-zone wb-drop-zone-" ++ dockName), attribute "data-view-drop" dockName ] []) [ "left", "right", "bottom" ])

        railLink viewId =
            Maybe.map
                (\each ->
                    let
                        pick =
                            if leftShown == Just viewId then
                                Widget.Picked

                            else
                                Widget.Unpicked
                    in
                    Ui.Shell.link
                        { label =
                            each.title
                                ++ (case each.mark of
                                        Unmarked ->
                                            ""

                                        Dotted ->
                                            " · needs you"

                                        Counted count ->
                                            " · " ++ String.fromInt count
                                   )
                        , glyph = Widget.iconName each.icon
                        , place =
                            case pick of
                                Widget.Picked ->
                                    Ui.Shell.Current

                                Widget.Unpicked ->
                                    Ui.Shell.Elsewhere
                        , hook = Ui.Shell.Hook "view" each.id
                        }
                        (case ( pick, each.shows, ( parts.span, zoomed ) ) of
                            ( _, Opening ref, _ ) ->
                                handlers.act (OpenRef ref)

                            ( Widget.Picked, _, ( Narrow _, Just LeftPane ) ) ->
                                handlers.arrange [ Toggled "left" Hidden ]

                            ( Widget.Picked, _, ( Narrow _, _ ) ) ->
                                handlers.front LeftPane

                            ( Widget.Picked, _, ( Wide, _ ) ) ->
                                handlers.arrange [ Toggled "left" Hidden ]

                            ( Widget.Unpicked, _, _ ) ->
                                handlers.act (ShowView each.id)
                        )
                )
                (viewOf viewId)

        navigation =
            if List.isEmpty frame.rail && List.isEmpty frame.foot then
                Ui.Shell.MenusOnly

            else
                Ui.Shell.Rail (List.filterMap railLink frame.rail) (List.filterMap railLink frame.foot)

        header =
            let
                placeOf chosen =
                    if chosen then
                        Ui.Shell.Current

                    else
                        Ui.Shell.Elsewhere

                navOf head =
                    case head of
                        Menu named ->
                            [ Ui.Shell.menu { key = named.id ++ "-menu", label = named.text, trigger = named.text, glyph = Widget.iconName named.icon }
                                (List.concatMap
                                    (\section ->
                                        (if String.isEmpty section.heading then
                                            []

                                         else
                                            [ Ui.Shell.note section.heading ]
                                        )
                                            ++ List.map (\( label, run ) -> Maybe.withDefault (Ui.Shell.note label) (Maybe.map (Ui.Shell.entry label Ui.Shell.Elsewhere Ui.Shell.Unhooked) run)) section.items
                                    )
                                    named.sections
                                )
                            ]

                        ModeSwitch modes ->
                            List.map
                                (\name ->
                                    Ui.Shell.item
                                        { label =
                                            if reviewMode desktop == Just name && parts.reviewing > 0 then
                                                name ++ " · " ++ String.fromInt parts.reviewing

                                            else
                                                name
                                        , place = placeOf (name == layout.name)
                                        , hooks =
                                            Ui.Shell.Hook "mode" name
                                                :: (if reviewMode desktop == Just name then
                                                        [ Ui.Shell.Hook "count" (String.fromInt parts.reviewing) ]

                                                    else
                                                        []
                                                   )
                                        }
                                        (handlers.act (SwitchLayout name))
                                )
                                modes

                        LayoutMenu ->
                            [ Ui.Shell.menu { key = "layout-menu", label = "Layout", trigger = "Layout: " ++ layout.name, glyph = "template" }
                                (List.map (\each -> Ui.Shell.entry each.name (placeOf (each.name == layout.name)) (Ui.Shell.Hook "layout" each.name) (handlers.act (SwitchLayout each.name))) desktop.layouts
                                    ++ [ Ui.Shell.entry ("Reset " ++ layout.name) Ui.Shell.Elsewhere (Ui.Shell.Hook "layout-action" "reset") (arrange [ Reset ])
                                       , Ui.Shell.entry ("Save " ++ layout.name ++ " as code") Ui.Shell.Elsewhere (Ui.Shell.Hook "layout-action" "save") handlers.save
                                       ]
                                )
                            ]

                        _ ->
                            []

                summoned head =
                    case ( head, canvasView ) of
                        ( Summoner summoner, Just _ ) ->
                            [ Ui.Shell.press
                                { key = "summon-" ++ summoner.dock
                                , label = summoner.text ++ Maybe.withDefault "" (Maybe.map (\found -> " (" ++ found ++ ")") (chordFor ("Toggle " ++ summoner.dock)))
                                , glyph = Widget.iconName summoner.icon
                                , badge = Ui.Shell.Unbadged
                                , stance =
                                    case dockVisibility current arrangement summoner.dock of
                                        Shown ->
                                            Ui.Shell.Pressed Ui.Shell.Current

                                        Hidden ->
                                            Ui.Shell.Pressed Ui.Shell.Elsewhere
                                , hooks = [ Ui.Shell.Hook "summon" summoner.dock ]
                                }
                                (handlers.act (ToggleView summoner.dock))
                            ]

                        _ ->
                            []

                has wanted =
                    List.any (\head -> shapeOf head == wanted) desktop.header

                actions =
                    List.concat
                        [ if has Searching then
                            [ Ui.Shell.press { key = "command-centre", label = "Search files, symbols and commands (⌘P)", glyph = "search", badge = Ui.Shell.Unbadged, stance = Ui.Shell.Plain, hooks = [] } handlers.palette ]

                          else
                            []
                        , List.concatMap summoned desktop.header
                        , if has Queueing then
                            [ Ui.Shell.press { key = "queue-action", label = "Waiting for you: " ++ String.fromInt parts.waiting, glyph = "task", badge = Ui.Shell.Counted parts.waiting, stance = Ui.Shell.Plain, hooks = [] } handlers.queue ]

                          else
                            []
                        , if has Meeting then
                            [ Ui.Shell.opens { key = "invite-action", label = "Invite a person", glyph = "user--follow", badge = Ui.Shell.Unbadged, hooks = [] } [ parts.people ] ]

                          else
                            []
                        , if has Hearing then
                            [ Ui.Shell.press
                                { key = "notifications-action"
                                , label = "Notifications: " ++ String.fromInt parts.unread ++ " unread"
                                , glyph = "notification"
                                , badge = Ui.Shell.Counted parts.unread
                                , stance =
                                    case parts.notices of
                                        Shown ->
                                            Ui.Shell.Expanded Ui.Shell.Current

                                        Hidden ->
                                            Ui.Shell.Expanded Ui.Shell.Elsewhere
                                , hooks = []
                                }
                                handlers.notices
                            ]

                          else
                            []
                        , if has Meeting then
                            [ Ui.Shell.opens { key = "user-action", label = parts.you.label, glyph = "user--avatar", badge = Ui.Shell.Unbadged, hooks = [] } parts.you.panel ]

                          else
                            []
                        , [ Ui.Shell.opens { key = "presets", label = "Workspace preset: " ++ parts.preset, glyph = "switcher", badge = Ui.Shell.Unbadged, hooks = [ Ui.Shell.Hook "preset" parts.preset, Ui.Shell.Hook "place" "header" ] }
                                [ Ui.Shell.switcher "Workspace preset" parts.switches ]
                          ]
                        ]
            in
            Ui.Shell.header { label = "TeaIDE", product = "TeaIDE", home = "#" } (List.concatMap navOf desktop.header) actions navigation

        statusItem item =
            case item.shows of
                Fact fact ->
                    let
                        inner =
                            Maybe.withDefault [] (Maybe.map (\shape -> [ Widget.icon (Widget.iconName shape) (class "wb-status-icon" :: iconTone shape) ]) fact.icon)
                                ++ [ Html.span [] [ Html.text fact.text ] ]
                    in
                    case fact.run of
                        Just message ->
                            Ui.Content.tooltip Ui.Content.Above { key = "status-" ++ item.id, label = fact.tip } (\described -> Html.button [ class "wb-status-item", described, attribute "type" "button", attribute "data-status" item.id, Html.Events.onClick message ] inner)

                        Nothing ->
                            Ui.Content.tooltip Ui.Content.Above { key = "status-" ++ item.id, label = fact.tip } (\described -> Html.span [ class "wb-status-item", described, attribute "data-status" item.id ] inner)

                Indicator indicator ->
                    case indicator of
                        CursorPosition ->
                            Maybe.withDefault (Html.text "") (Maybe.map (\line -> Html.span [ class "wb-status-item", attribute "data-status" item.id ] [ Html.text ("Ln " ++ String.fromInt line) ]) parts.cursor)

                        FileEncoding ->
                            Maybe.withDefault (Html.text "") (Maybe.map (\_ -> Ui.Content.tooltip Ui.Content.Above { key = "status-" ++ item.id, label = "TeaIDE opens and writes UTF-8 only" } (\described -> Html.span [ class "wb-status-item", described, attribute "data-status" item.id ] [ Html.text "UTF-8" ])) parts.language)

                        FileLanguage ->
                            Maybe.withDefault (Html.text "") (Maybe.map (\language -> Html.span [ class "wb-status-item", attribute "data-status" item.id ] [ Html.text language ]) parts.language)

                        OpenProblems ->
                            let
                                counted number word =
                                    String.fromInt number
                                        ++ " "
                                        ++ word
                                        ++ (if number == 1 then
                                                ""

                                            else
                                                "s"
                                           )

                                toned number tone =
                                    if number > 0 then
                                        tone

                                    else
                                        ""
                            in
                            Ui.Content.tooltip Ui.Content.Above
                                { key = "status-" ++ item.id, label = "Problems in open files: " ++ counted parts.problems.errors "error" ++ " · " ++ counted parts.problems.warnings "warning" }
                                (\described ->
                                    Html.button
                                        [ class "wb-status-item"
                                        , described
                                        , attribute "type" "button"
                                        , attribute "data-status" item.id
                                        , Html.Events.onClick (handlers.act (ShowView "problems"))
                                        ]
                                        (case ( parts.problems.errors, parts.problems.warnings ) of
                                            ( 0, 0 ) ->
                                                [ Widget.icon "checkmark" [ class "wb-status-icon" ], Html.span [] [ Html.text "No problems" ] ]

                                            ( errors, warnings ) ->
                                                [ Widget.icon "error--filled" [ class ("wb-status-icon" ++ toned errors " tone-danger") ]
                                                , Html.span [] [ Html.text (String.fromInt errors) ]
                                                , Widget.icon "warning--alt--filled" [ class ("wb-status-icon" ++ toned warnings " tone-caution") ]
                                                , Html.span [] [ Html.text (String.fromInt warnings) ]
                                                ]
                                        )
                                )

                        CoreConnection ->
                            case parts.connected of
                                Linked ->
                                    Ui.Content.tooltip Ui.Content.Above { key = "status-" ++ item.id, label = "Connected to the core" } (\described -> Html.span [ class "wb-status-item", described, attribute "data-status" item.id ] [ Widget.icon "connect" [ class "wb-status-icon tone-good" ], Html.span [] [ Html.text "Core" ] ])

                                Unlinked ->
                                    Ui.Content.tooltip Ui.Content.Above { key = "status-" ++ item.id, label = "Connection to the core lost" } (\described -> Html.span [ class "wb-status-item", described, attribute "data-status" item.id ] [ Widget.icon "warning--alt--filled" [ class "wb-status-icon tone-caution" ], Html.span [] [ Html.text "Core lost" ] ])

                        Workspaces ->
                            Maybe.withDefault (Html.text "")
                                (Maybe.map
                                    (\( found, spaces ) ->
                                        let
                                            current_ =
                                                Tiling.number found.tiling
                                        in
                                        Html.div
                                            [ class "wb-tags"
                                            , attribute "role" "tablist"
                                            , attribute "aria-label" "Workspaces"
                                            , attribute "data-status" item.id
                                            , Html.Events.on "tile-send" (Decode.map2 (\tile space -> handlers.tiles (Tiles.Sent tile space)) (Decode.at [ "detail", "tile" ] Decode.string) (Decode.at [ "detail", "space" ] Decode.int))
                                            ]
                                            (List.filterMap
                                                (\space ->
                                                    let
                                                        name =
                                                            Maybe.withDefault "" (Maybe.map .name (List.head (List.drop (space.number - 1) spaces)))

                                                        urgent =
                                                            List.member space.number found.session.urgent
                                                    in
                                                    if List.isEmpty space.tiles && space.number /= current_ && String.isEmpty name then
                                                        Nothing

                                                    else
                                                        Just
                                                            (Ui.Content.tooltip Ui.Content.Above
                                                                { key = "space-" ++ String.fromInt space.number, label = "Workspace " ++ String.fromInt space.number ++ " " ++ name ++ ": " ++ String.fromInt (List.length space.tiles) ++ " tiles" }
                                                             <|
                                                                \described ->
                                                                Html.button
                                                                ([ described, class
                                                                    ("wb-status-item wb-tag"
                                                                        ++ (if space.number == current_ then
                                                                                " wb-tag-current"

                                                                            else
                                                                                ""
                                                                           )
                                                                        ++ (if List.isEmpty space.tiles then
                                                                                " wb-tag-empty"

                                                                            else
                                                                                ""
                                                                           )
                                                                    )
                                                                 , attribute "type" "button"
                                                                 , attribute "role" "tab"
                                                                 , attribute "aria-selected"
                                                                    (if space.number == current_ then
                                                                        "true"

                                                                     else
                                                                        "false"
                                                                    )
                                                                 , attribute "data-space" (String.fromInt space.number)
                                                                 , attribute "data-tile-space" (String.fromInt space.number)
                                                                 , Html.Events.onClick (handlers.tiles (Tiles.Arranged (Tiling.ShowSpace space.number)))
                                                                 ]
                                                                )
                                                                ([ Html.span [ class "wb-tag-number" ] [ Html.text (String.fromInt space.number) ] ]
                                                                    ++ (if String.isEmpty name then
                                                                            []

                                                                        else
                                                                            [ Html.span [ class "wb-tag-name" ] [ Html.text name ] ]
                                                                       )
                                                                    ++ (if urgent then
                                                                            [ Html.span [ class "wb-tag-urgent", attribute "aria-label" "Something landed here" ] [] ]

                                                                        else
                                                                            []
                                                                       )
                                                                )
                                                            )
                                                )
                                                (Tiling.spaces found.tiling)
                                            )
                                    )
                                    tiledNow
                                )

                        TileLayout ->
                            Maybe.withDefault (Html.text "")
                                (Maybe.map
                                    (\( found, _ ) ->
                                        let
                                            now =
                                                (Tiling.current found.tiling).layout

                                            entry label act =
                                                Html.node "cds-menu-item" [ attribute "label" label, attribute "data-tiling" label, Html.Events.onClick act ] []
                                        in
                                        Html.node "cds-menu-button"
                                            [ attribute "label" (Tiling.named now), attribute "kind" "ghost", attribute "size" "xs", attribute "menu-alignment" "top-start", class "wb-tiling-menu", attribute "data-status" item.id ]
                                            [ Html.node "cds-menu"
                                                []
                                                ([ entry "Dwindle" (handlers.tiles (Tiles.Arranged (Tiling.LayTiles Tiling.Dwindle)))
                                                 , entry "Master" (handlers.tiles (Tiles.Arranged (Tiling.LayTiles Tiling.Master)))
                                                 , entry "Columns and rows" (handlers.tiles (Tiles.Arranged (Tiling.LayTiles Tiling.Even)))
                                                 , entry "Monocle" (handlers.tiles (Tiles.Arranged Tiling.ToggleMonocle))
                                                 , entry "Turn the other way" (handlers.tiles (Tiles.Arranged Tiling.TurnTiles))
                                                 , Html.node "cds-menu-item-divider" [] []
                                                 , entry ("Reset " ++ layout.name) (arrange [ Reset ])
                                                 , entry ("Save " ++ layout.name ++ " as code") handlers.save
                                                 ]
                                                )
                                            ]
                                    )
                                    tiledNow
                                )

                        TileTitle ->
                            Maybe.withDefault (Html.text "")
                                (Maybe.andThen
                                    (\( found, _ ) ->
                                        Maybe.andThen
                                            (\key ->
                                                Maybe.map
                                                    (\shown ->
                                                        Ui.Content.tooltip Ui.Content.Above { key = "status-" ++ item.id, label = (shown.title ++ " " ++ shown.detail) } (\described -> Html.span [ class "wb-status-item wb-tile-focus", described, attribute "data-status" item.id ]
                                                            [ Widget.icon shown.icon [ class "wb-status-icon" ], Html.span [] [ Html.text shown.title ] ])
                                                    )
                                                    (tileView key)
                                            )
                                            (Tiling.focused found.tiling)
                                    )
                                    tiledNow
                                )

                        QueueCount ->
                            Html.button
                                [ class "wb-status-item"
                                , attribute "type" "button"
                                , id "queue-action"
                                , attribute "aria-label" ("Waiting for you: " ++ String.fromInt parts.waiting)
                                , attribute "data-status" item.id
                                , Html.Events.onClick handlers.queue
                                ]
                                [ Widget.icon "task"
                                    [ class
                                        (if parts.waiting > 0 then
                                            "wb-status-icon tone-caution"

                                         else
                                            "wb-status-icon"
                                        )
                                    ]
                                , Html.span [] [ Html.text (String.fromInt parts.waiting) ]
                                ]

                        Commands ->
                            Ui.Content.tooltip Ui.Content.Above { key = "status-" ++ item.id, label = "Search files, symbols and commands" } (\described -> Html.button [ class "wb-status-item wb-status-commands", described, attribute "type" "button", id "command-centre", attribute "data-status" item.id, Html.Events.onClick handlers.palette ]
                                [ Widget.icon "search" [ class "wb-status-icon" ], chips "⌘P" ]
                            )

                        NoticeBell ->
                            Html.Keyed.node "span"
                                [ class "wb-status-said" ]
                                (Maybe.withDefault []
                                    (Maybe.map
                                        (\said ->
                                            let
                                                ( number, glyph, text ) =
                                                    case said of
                                                        Told told words ->
                                                            ( told, [], words )

                                                        Warned told words ->
                                                            ( told, [ Widget.icon "warning--alt--filled" [ class "wb-status-icon tone-caution" ] ], words )
                                            in
                                            [ ( String.fromInt number
                                              , Ui.Content.tooltip Ui.Content.Above { key = "status-message", label = text } (\described -> Html.span [ class "wb-status-item wb-status-message", described, attribute "role" "status", Html.Events.on "animationend" (Decode.succeed (handlers.quieted number)) ]
                                                    (glyph ++ [ Html.span [] [ Html.text text ] ]))
                                              )
                                            ]
                                        )
                                        parts.said
                                    )
                                    ++ [ ( "bell"
                                         , Ui.Content.tooltip Ui.Content.Above { key = "status-" ++ item.id, label = ("Notifications: " ++ String.fromInt parts.unread ++ " unread") } (\described -> Html.button [ class "wb-status-item", described, attribute "type" "button", attribute "data-status" item.id, Html.Events.onClick handlers.notices ]
                                            (Widget.icon "notification" [ class "wb-status-icon" ]
                                                :: (if parts.unread == 0 then
                                                        []

                                                    else
                                                        [ Html.span [ class "wb-status-unread" ] [ Html.text (String.fromInt parts.unread) ] ]
                                                   )
                                            )
                                         )
                                         )
                                       ]
                                )

        iconTone shape =
            case shape of
                Widget.SuccessIcon ->
                    [ class "tone-good" ]

                Widget.FailureIcon ->
                    [ class "tone-danger" ]

                Widget.RunningIcon ->
                    [ class "tone-accent" ]

                Widget.AttentionIcon ->
                    [ class "tone-caution" ]

                _ ->
                    []

        side wanted =
            List.sortBy .rank (List.filter (\item -> item.side == wanted) desktop.status)

        zoomedTo pane shown =
            case zoomed of
                Nothing ->
                    shown

                Just wanted ->
                    if wanted == pane then
                        Shown

                    else
                        Hidden

        dockPane dockName dock tree least most tabbed =
            Maybe.map
                (\found ->
                    { key = dockName
                    , least = least
                    , most =
                        case zoomed of
                            Just _ ->
                                Nothing

                            Nothing ->
                                most
                    , extent = ( "pixels", Encode.int dock.size )
                    , shown = zoomedTo (paneOf dockName) (shownOf dockName dock)
                    , body = gridView dockName tabbed found
                    }
                )
                tree

        startNow =
            case frame.center of
                Started _ ->
                    parts.start

                _ ->
                    Nothing

        homeNow =
            case frame.center of
                Homed _ ->
                    parts.home

                _ ->
                    Nothing

        surfacesKept shownSurface recent pinned =
            List.filterMap
                (\key ->
                    Maybe.map
                        (\each ->
                            ( key
                            , Html.div [ class "wb-view wb-surface st-surface", attribute "data-view" each.id, attribute "data-surface" key ]
                                (if Just key == shownSurface then
                                    body each

                                 else
                                    [ Widget.view (Tuple.second (content each)) ]
                                )
                            )
                        )
                        (viewOf (String.dropLeft 5 key))
                )
                (List.foldl
                    (\key known ->
                        if List.member key known || not (String.startsWith "view:" key) then
                            known

                        else
                            known ++ [ key ]
                    )
                    []
                    (List.filterMap identity [ shownSurface ]
                        ++ recent
                        ++ List.filter
                            (\key ->
                                case Maybe.map .shows (viewOf (String.dropLeft 5 key)) of
                                    Just (Drawn widget) ->
                                        case Widget.peek widget of
                                            Widget.Terminal _ ->
                                                True

                                            _ ->
                                                False

                                    _ ->
                                        False
                            )
                            pinned
                    )
                )

        launched =
            Encode.list
                (\( chord, launcher ) ->
                    Encode.object
                        [ ( "key", Encode.string chord.key )
                        , ( "mod", Encode.bool (List.member Mod chord.modifiers) )
                        , ( "shift", Encode.bool (List.member Shift chord.modifiers) )
                        , ( "alt", Encode.bool (List.member Alt chord.modifiers) )
                        , ( "run"
                          , Encode.string
                                (case launcher of
                                    ToStart ->
                                        "start"

                                    NextApp ->
                                        "next"

                                    PreviousApp ->
                                        "previous"
                                )
                          )
                        ]
                )
                desktop.launchers

        homeRoot found =
            let
                placed =
                    Maybe.withDefault { dock = [], pages = [] } (home current arrangement)

                shownSurface =
                    Maybe.andThen .surface found.app

                drawnHome =
                    HomeScreen.view { event = handlers.start }
                        { session = found.session
                        , dock = placed.dock
                        , pages = placed.pages
                        , screen = found.screen
                        , face = found.face
                        , activity = found.activity
                        , decisions = found.decisions
                        , place =
                            String.join " · "
                                (List.filterMap identity
                                    [ found.project
                                    , List.head
                                        (List.filterMap
                                            (\item ->
                                                case ( item.id, item.shows ) of
                                                    ( "branch", Fact fact ) ->
                                                        Just fact.text
    
                                                    _ ->
                                                        Nothing
                                            )
                                            desktop.status
                                        )
                                    ]
                                )
                        , draft = found.draft
                        , modelChip = found.modelChip
                        , commandsKey = found.commandsKey
                        , app = found.app
                        , chats = found.chats
                        , chat = found.chat
                        , guest = found.guest
                        , working = found.working
                        , waiting = parts.waiting
                        , offered =
                            let
                                hidden =
                                    Maybe.withDefault [] (Maybe.map .hidden (Arrange.homed current.layout.name arrangement))
    
                                ( taken, others ) =
                                    List.partition (\entry -> List.member entry.key hidden)
                                        (List.filter (\entry -> not (List.member entry.key (placed.dock ++ List.concatMap (Springboard.tiles >> List.map .key) placed.pages))) found.offered)
                            in
                            List.map (\entry -> { key = entry.key, title = entry.title }) (taken ++ others)
                        , chords = launched
                        , switchKey =
                            Maybe.withDefault "⌥Tab"
                                (List.head
                                    (List.filterMap
                                        (\( chord, launcher ) ->
                                            if launcher == NextApp then
                                                Just (chordText desktop.leader chord)
    
                                            else
                                                Nothing
                                        )
                                        desktop.launchers
                                    )
                                )
                        , held = found.held
                        , stop = found.stop
                        , more = found.more
                        , history = found.history
                        , nudge = found.nudge
                        , account =
                            { marker = Widget.surface "Devices"
                            , sheet =
                                Maybe.andThen
                                    (\sheet ->
                                        Maybe.map
                                            (\badge -> { badge = badge, heading = sheet.heading, body = List.map Widget.view sheet.body, asks = sheet.asks })
                                            (case sheet.opener of
                                                Widget.OpenedByFace name ->
                                                    Just (Ui.Os.Named name)

                                                Widget.OpenedByWords words ->
                                                    Just (Ui.Os.Worded words)

                                                Widget.OpenedByShare ->
                                                    Nothing
                                            )
                                    )
                                    (Maybe.andThen Widget.sheetOf (parts.widget "Devices"))
                            }
                        , people =
                            { marker = Widget.surface "Share"
                            , sheet =
                                Maybe.andThen
                                    (\sheet ->
                                        case sheet.opener of
                                            Widget.OpenedByShare ->
                                                Just { heading = sheet.heading, body = List.map Widget.view sheet.body, asks = sheet.asks }

                                            _ ->
                                                Nothing
                                    )
                                    (Maybe.andThen Widget.sheetOf (parts.widget "Share"))
                            }
                        }
            in
            Ui.Os.root
                { layout = layout.name
                , showing =
                    case found.session.showing of
                        Start.Home ->
                            "start"

                        Start.Showing key ->
                            key
                }
                { screen = drawnHome.screen
                , layer = List.sortBy Tuple.first (surfacesKept shownSurface found.session.recent (placed.dock ++ List.concatMap (Springboard.tiles >> List.map .key) placed.pages) ++ parts.surfaces)
                , system = drawnHome.system
                }

        startRoot found =
            let
                shownSurface =
                    Maybe.andThen .surface found.app

                startSurfaces =
                    surfacesKept shownSurface found.session.recent (Mosaic.keys found.mosaic)

                app =
                    Maybe.map
                        (\shown ->
                            { key = shown.key
                            , surface = shown.surface
                            , title = shown.title
                            , detail = shown.detail
                            , icon = shown.icon
                            , actions =
                                Maybe.withDefault []
                                    (Maybe.andThen
                                        (\surface ->
                                            if String.startsWith "view:" surface then
                                                Maybe.map (\each -> List.map Widget.view (Tuple.first (content each))) (viewOf (String.dropLeft 5 surface))

                                            else
                                                Nothing
                                        )
                                        shownSurface
                                    )
                            , pinning =
                                if List.member shown.key (Mosaic.keys found.mosaic) then
                                    Start.Pinned

                                else
                                    Start.Unpinned
                            }
                        )
                        found.app

                topCount count =
                    if count == 0 then
                        []

                    else
                        [ Html.span [ class "st-top-count cds--type-label-01" ] [ Html.text (String.fromInt count) ] ]

                topOf head =
                        case head of
                            CommandCentre ->
                                Just
                                    (Html.div [ class "st-search-host" ]
                                        [ Html.button [ class "wb-command-centre-field st-search", id "command-centre", attribute "type" "button", Html.Events.onClick handlers.palette ]
                                            [ Widget.icon "search" [ class "wb-command-centre-icon" ]
                                            , Html.span [ class "cds--type-body-compact-01" ] [ Html.text "Search files, symbols and commands" ]
                                            , chips "⌘P"
                                            ]
                                        ]
                                    )

                            ReviewQueue ->
                                Just
                                    (Ui.Content.tooltip Ui.Content.Below
                                        { key = "start-queue", label = "Waiting for you: " ++ String.fromInt parts.waiting }
                                        (\described ->
                                            Html.button
                                                [ class "st-top-action"
                                                , described
                                                , attribute "type" "button"
                                                , id "queue-action"
                                                , attribute "aria-label" ("Waiting for you: " ++ String.fromInt parts.waiting)
                                                , Html.Events.onClick handlers.queue
                                                ]
                                                (Widget.icon "task" [] :: topCount parts.waiting)
                                        )
                                    )

                            NoticePanel ->
                                Just
                                    (Ui.Content.tooltip Ui.Content.Below
                                        { key = "start-notifications", label = "Notifications" }
                                        (\described ->
                                            Html.button
                                                [ class "st-top-action"
                                                , described
                                                , attribute "type" "button"
                                                , id "notifications-action"
                                                , attribute "aria-label" ("Notifications: " ++ String.fromInt parts.unread ++ " unread")
                                                , Html.Events.onClick handlers.notices
                                                ]
                                                (Widget.icon "notification" [] :: topCount parts.unread)
                                        )
                                    )

                            People ->
                                Just (Html.div [ class "wb-people" ] [ parts.people ])

                            LayoutMenu ->
                                let
                                    entry label act extra =
                                        Html.node "cds-menu-item" ([ attribute "label" label, Html.Events.onClick act ] ++ extra) []
                                in
                                Just
                                    (Html.node "cds-menu-button"
                                        [ attribute "label" "Layout", attribute "kind" "ghost", attribute "size" "sm", attribute "menu-alignment" "bottom-end", class "st-layout-menu", id "layout-menu" ]
                                        [ Html.node "cds-menu"
                                            []
                                            ([ entry ("Reset " ++ layout.name) (arrange [ Reset ]) [ attribute "data-layout-action" "reset" ]
                                             , entry ("Save " ++ layout.name ++ " as code") handlers.save [ attribute "data-layout-action" "save" ]
                                             ]
                                            )
                                        ]
                                    )

                            Menu _ ->
                                Nothing

                            ModeSwitch _ ->
                                Nothing

                            Summoner _ ->
                                Nothing

                top =
                    { lead = [ parts.presets Presets.StartBar ]
                    , centre =
                        List.filterMap
                            (\head ->
                                case head of
                                    CommandCentre ->
                                        topOf head

                                    _ ->
                                        Nothing
                            )
                            desktop.header
                    , trail =
                        List.filterMap
                            (\head ->
                                case head of
                                    CommandCentre ->
                                        Nothing

                                    _ ->
                                        topOf head
                            )
                            desktop.header
                    }

                appTop =
                    parts.presets Presets.StartBar
                        :: List.filterMap topOf
                        (List.filter
                            (\head ->
                                case head of
                                    ReviewQueue ->
                                        True

                                    NoticePanel ->
                                        True

                                    _ ->
                                        False
                            )
                            desktop.header
                        )

                facts =
                    Html.div [ class "st-facts", attribute "role" "status", attribute "aria-label" "Status" ]
                        (List.filterMap
                            (\item ->
                                case item.shows of
                                    Fact fact ->
                                        let
                                            inner =
                                                Maybe.withDefault [] (Maybe.map (\shape -> [ Widget.icon (Widget.iconName shape) (class "wb-status-icon" :: iconTone shape) ]) fact.icon)
                                                    ++ [ Html.span [] [ Html.text fact.text ] ]
                                        in
                                        Just
                                            (case fact.run of
                                                Just message ->
                                                    Ui.Content.tooltip Ui.Content.Below { key = "start-" ++ item.id, label = fact.tip } (\described -> Html.button [ class "st-fact cds--type-label-01", described, attribute "type" "button", attribute "data-status" item.id, Html.Events.onClick message ] inner)

                                                Nothing ->
                                                    Ui.Content.tooltip Ui.Content.Below { key = "start-" ++ item.id, label = fact.tip } (\described -> Html.span [ class "st-fact cds--type-label-01", described, attribute "data-status" item.id ] inner)
                                            )

                                    Indicator _ ->
                                        Nothing
                            )
                            (List.sortBy .rank desktop.status)
                        )

                said =
                    Maybe.withDefault (Html.text "")
                        (Maybe.map
                            (\told ->
                                let
                                    ( number, words ) =
                                        case told of
                                            Told at text ->
                                                ( at, text )

                                            Warned at text ->
                                                ( at, text )
                                in
                                Ui.Content.tooltip Ui.Content.Below { key = "start-said", label = words } (\described -> Html.span [ class "st-said cds--type-label-01", described, attribute "role" "status", Html.Events.on "animationend" (Decode.succeed (handlers.quieted number)) ] [ Html.text words ])
                            )
                            parts.said
                        )

                lost =
                    case parts.connected of
                        Linked ->
                            Html.text ""

                        Unlinked ->
                            Ui.Content.tooltip Ui.Content.Below { key = "start-core", label = "Connection to the core lost" } (\described -> Html.span [ class "st-said cds--type-label-01", described, attribute "data-status" "core" ] [ Widget.icon "warning--alt--filled" [ class "tone-caution" ], Html.text "Core lost" ])
            in
            Html.div
                [ class "wb wb-start st cds--layout--size-sm cds--layout--density-condensed"
                , id "code"
                , attribute "data-layout" layout.name
                , attribute "data-showing"
                    (case found.session.showing of
                        Start.Home ->
                            "start"

                        Start.Showing key ->
                            key
                    )
                ]
                (Start.view { event = handlers.start }
                    { mosaic = found.mosaic
                    , session = found.session
                    , face = found.face
                    , form = found.form
                    , top = top
                    , appTop = appTop
                    , app = app
                    , sections = found.sections
                    , chords = launched
                    , said = Html.span [ class "st-said-host" ] [ facts, lost, said ]
                    }
                    ++ [ Html.Keyed.node "x-layer" [ class "wb-layer st-layer" ] (List.sortBy Tuple.first (startSurfaces ++ parts.surfaces))
                       , parts.toasts
                       ]
                )
    in
    case ( startNow, homeNow ) of
        ( Just found, _ ) ->
            startRoot found

        ( Nothing, Just found ) ->
            homeRoot found

        ( Nothing, Nothing ) ->
            Html.div
                [ class
                    ("wb cds--layout--size-sm cds--layout--density-condensed"
                        ++ (if List.isEmpty desktop.header then
                                " wb-headless"

                            else
                                ""
                           )
                        ++ (case tiledNow of
                                Just _ ->
                                    " wb-tiled"

                                Nothing ->
                                    ""
                           )
                    )
                , id "code"
                , attribute "data-layout" layout.name
                , attribute "data-span"
                    (case parts.span of
                        Narrow _ ->
                            "narrow"

                        Wide ->
                            "wide"
                    )
                , attribute "data-canvas" (Maybe.withDefault "" (Maybe.map .id canvasView))
                , attribute "data-code"
                    (case canvasShown of
                        Shown ->
                            "shown"

                        Hidden ->
                            "hidden"
                    )
                , attribute "data-bottom"
                    (case dockVisibility current arrangement "bottom" of
                        Shown ->
                            "shown"

                        Hidden ->
                            "hidden"
                    )
                , attribute "data-maximized"
                    (case zoomed of
                        Just LeftPane ->
                            "left"

                        Just RightPane ->
                            "right"

                        Just BottomPane ->
                            "bottom"

                        Just EditorsPane ->
                            "editors"

                        Nothing ->
                            ""
                    )
                , Html.Events.on "view-drop"
                    (Decode.map2 (\viewId target -> arrange (moving viewId target current))
                        (Decode.at [ "detail", "view" ] Decode.string)
                        (Decode.at [ "detail", "stack" ] Decode.string)
                    )
                ]
                [ if List.isEmpty desktop.header then
                    Html.text ""

                  else
                    header
                , Ui.Ide.window
                    (case ( desktop.header, navigation ) of
                        ( _ :: _, Ui.Shell.Rail _ _ ) ->
                            Ui.Ide.WithRail

                        _ ->
                            Ui.Ide.WithoutRail
                    )
                    { label = layout.name, front = fronts }
                    (let
                        candidates =
                            List.filterMap identity
                                [ Maybe.map
                                    (\pane ->
                                        case ( canvasView, ( canvasShown, pane.shown, parts.tabs ) ) of
                                            ( Nothing, _ ) ->
                                                pane

                                            ( Just _, ( Shown, Shown, _ ) ) ->
                                                pane

                                            ( Just _, ( Shown, Hidden, 0 ) ) ->
                                                { pane | shown = Shown }

                                            ( Just _, _ ) ->
                                                { pane | shown = Hidden }
                                    )
                                    (dockPane "left" frame.left current.placed.left 160 (Just 640) Titled)
                                , Maybe.map
                                    (\_ ->
                                        { key = "code"
                                        , least = 320
                                        , most = Nothing
                                        , extent = ( "share", Encode.int 5 )
                                        , shown = codeShown
                                        , body =
                                            Html.div [ class "wb-code-panel", attribute "data-code-panel" "" ]
                                                [ Maybe.withDefault (Html.text "")
                                                    (Maybe.map
                                                        (\back ->
                                                            Html.div [ class "wb-code-back" ]
                                                                [ Html.button [ class "wb-code-back-button cds--type-label-01", attribute "type" "button", id "code-back", Html.Events.onClick back.run ]
                                                                    [ Widget.icon "arrow--left" [ class "wb-code-back-icon" ], Html.span [] [ Html.text back.label ], chips "Esc" ]
                                                                ]
                                                        )
                                                        parts.back
                                                    )
                                                , parts.editors
                                                ]
                                        }
                                    )
                                    canvasView
                                , Just
                                    { key = "center"
                                    , least = 320
                                    , most = Nothing
                                    , extent = ( "share", Encode.int 1 )
                                    , shown =
                                        case ( zoomed, ( parts.span, canvasView, codeShown ) ) of
                                            ( Just LeftPane, _ ) ->
                                                Hidden

                                            ( Just RightPane, _ ) ->
                                                Hidden

                                            ( Just EditorsPane, ( Narrow _, Just _, Shown ) ) ->
                                                Hidden

                                            _ ->
                                                Shown
                                    , body =
                                        let
                                            lower =
                                                dockPane "bottom" frame.bottom current.placed.bottom 80 Nothing Tabbed
                                        in
                                        Ui.Ide.stacked
                                            { key = "center"
                                            , label = "Resize the bottom panel"
                                            , rows =
                                                case ( zoomedTo EditorsPane Shown, Maybe.map .shown lower ) of
                                                    ( Shown, Just Shown ) ->
                                                        Ui.Ide.Both (Maybe.withDefault frame.bottom.size (Arrange.size layout.name "center" "bottom" arrangement))

                                                    ( Hidden, Just Shown ) ->
                                                        Ui.Ide.LowerAlone

                                                    _ ->
                                                        Ui.Ide.UpperAlone
                                            , onResize = \height -> arrange [ Resized "center" [ ( "bottom", max 80 height ) ] ]
                                            , onReset = arrange [ Resized "center" [] ]
                                            }
                                            ( "editors", centre )
                                            ( "bottom", Maybe.withDefault (Html.text "") (Maybe.map .body lower) )
                                    }
                                , dockPane "right" frame.right current.placed.right 240 (Just 720) Titled
                                ]

                        shownPanes =
                            List.filterMap
                                (\pane ->
                                    case pane.shown of
                                        Shown ->
                                            Just pane

                                        Hidden ->
                                            Nothing
                                )
                                candidates

                        placedRegion pane =
                            Ui.Ide.region
                                { key = pane.key
                                , ground =
                                    if pane.key == "left" || pane.key == "right" then
                                        Ui.WithBackground

                                    else
                                        Ui.Transparent
                                }
                                [ pane.body ]

                        kept key =
                            Arrange.size layout.name "frame" key arrangement

                        framed key size =
                            List.filterMap
                                (\other ->
                                    Maybe.map (Tuple.pair other)
                                        (if other == key then
                                            size

                                         else
                                            kept other
                                        )
                                )
                                [ "left", "code", "right" ]

                        sized pane =
                            { region = placedRegion pane
                            , width =
                                case ( pane.key, kept pane.key ) of
                                    ( _, Just size ) ->
                                        Ui.Ide.Pixels size

                                    ( "left", Nothing ) ->
                                        Ui.Ide.Pixels frame.left.size

                                    ( "right", Nothing ) ->
                                        Ui.Ide.Pixels frame.right.size

                                    _ ->
                                        Ui.Ide.Shares 5 8
                            , label =
                                if pane.key == "code" then
                                    "Resize the code panel"

                                else
                                    "Resize the " ++ pane.key ++ " dock"
                            , onResize = \size -> arrange [ Resized "frame" (framed pane.key (Just (clamp pane.least (Maybe.withDefault size pane.most) size))) ]
                            , onReset = arrange [ Resized "frame" (framed pane.key Nothing) ]
                            }

                        nested others middle =
                            List.foldr
                                (\pane inner ->
                                    if pane.key == "right" then
                                        Ui.Ide.Trailing inner (sized pane)

                                    else
                                        Ui.Ide.Leading (sized pane) inner
                                )
                                (Ui.Ide.Alone (placedRegion middle))
                                others
                     in
                     case ( parts.span, List.partition (\pane -> pane.key == "center") shownPanes ) of
                        ( Wide, ( middle :: _, others ) ) ->
                            Ui.Ide.SideBySide (nested others middle)

                        ( Wide, ( [], first :: others ) ) ->
                            Ui.Ide.SideBySide (nested others first)

                        _ ->
                            Ui.Ide.OneAtATime (List.map placedRegion shownPanes)
                    )
                    [ floats
                    , zones
                    , Html.Keyed.node "x-layer"
                        (class "wb-layer"
                            :: (case tiledNow of
                                    Just _ ->
                                        [ Html.Events.on "surface-focus" (Decode.map (\key -> handlers.tiles (Tiles.Focused key)) (Decode.at [ "detail", "surface" ] Decode.string)) ]

                                    Nothing ->
                                        []
                               )
                        )
                        (List.sortBy Tuple.first (surfaces ++ parts.surfaces))
                    , leaderElement
                    , Html.div [ class "wb-which-key-host" ] [ whichKey ]
                    ]

                , case canvasView of
                    Just _ ->
                        Html.Keyed.node "div"
                            [ class "wb-canvas-said" ]
                            (Maybe.withDefault []
                                (Maybe.map
                                    (\said ->
                                        let
                                            ( number, text ) =
                                                case said of
                                                    Told told words ->
                                                        ( told, words )

                                                    Warned told words ->
                                                        ( told, words )
                                        in
                                        [ ( String.fromInt number
                                          , Ui.Content.tooltip Ui.Content.Above { key = "canvas-said", label = text } (\described -> Html.span [ class "wb-status-message cds--type-label-01", described, attribute "role" "status", Html.Events.on "animationend" (Decode.succeed (handlers.quieted number)) ]
                                                [ Html.span [] [ Html.text text ] ]
                                            )
                                          )
                                        ]
                                    )
                                    parts.said
                                )
                            )

                    Nothing ->
                        Html.footer [ class "wb-status", attribute "aria-label" "Status" ]
                            [ Html.div [ class "wb-status-side" ]
                                ((case desktop.header of
                                    [] ->
                                        [ parts.presets Presets.StatusLine ]

                                    _ ->
                                        []
                                 )
                                    ++ List.map statusItem (side Leading)
                                )
                            , Html.div [ class "wb-status-side wb-status-trailing" ] (List.map statusItem (side Trailing))
                            ]
                , parts.toasts
                ]


{-| What a header item is, without what it carries: the global actions are drawn in Carbon's order, not the program's.
-}
type Shape
    = Navigating
    | Summoning
    | Searching
    | Queueing
    | Hearing
    | Meeting


shapeOf : Head msg -> Shape
shapeOf head =
    case head of
        Menu _ ->
            Navigating

        ModeSwitch _ ->
            Navigating

        LayoutMenu ->
            Navigating

        Summoner _ ->
            Summoning

        CommandCentre ->
            Searching

        ReviewQueue ->
            Queueing

        NoticePanel ->
            Hearing

        People ->
            Meeting


{-| A tile as a program declares it: a view by its id, or a document.
-}
type Declared
    = Viewed String
    | Documented Widget.Ref


{-| Whether a stack draws its views as tabs, or titles the one the rail picked.
-}
type Tabbing
    = Tabbed
    | Titled
