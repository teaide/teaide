module Tiled exposing (Model, Msg, main, starter)

{-| The Tiled workspace pack: TeaIDE as a tiling window manager (i3, sway, dwm, Zellij). No docks and no rail around an editor: the whole centre is tiles over nine workspaces, every tile equal (an editor, a terminal, a review, an agent's thread, a widget or a screen, the Explorer), laid out by the workspace's layout (dwindle, master and stack, columns or rows, monocle) and driven from the keyboard after a leader, ⌘; (Ctrl+; elsewhere), so no key is taken from the editor or the terminal. One thin status line holds the workspaces, the layout, the focused tile, the agents and what waits for the person. It is a starter of the workspace program like the Classic IDE pack: the layers of the organization, the team, the project and the person apply over `starter`. Its views reuse the Classic IDE pack's widgets (IdeExplorer, IdeAgents, IdeReview, IdeWidgets) and the project's (Search, SourceControl, TestExplorer…); a new change for review opens on the Agents workspace and marks it.
-}

import Action exposing (Action(..), Arrangement(..), Ref(..), Tiler(..), Toward(..))
import Bus
import Desktop exposing (Center(..), HeaderItem(..), Indicator(..), Kind(..), Mark(..), Modifier(..), Shown(..), Shows(..), Side(..), StatusShows(..), System(..), Tile(..), Tiling(..), Trigger(..), When(..))
import Git
import Json.Decode as Decode
import Json.Encode as Encode
import Layer
import Live
import Widget


type alias Model =
    { widgets : List Bus.Hosted
    , budget : Bus.Budget
    , decisions : List Bus.Decision
    , branch : Branch
    , core : Layer.Core
    }


{-| The branch the project's checkout is on, and how far it is from its upstream.
-}
type Branch
    = Unread
    | OnBranch { name : String, ahead : Int, behind : Int }


type Msg
    = GotWidgets (List Bus.Hosted)
    | GotBudget Bus.Budget
    | GotDecisions (List Bus.Decision)
    | GotStatus Decode.Value
    | GotCore Layer.Core


main : Live.Program Model Msg (Desktop.Desktop Msg)
main =
    Layer.program starter []


starter : Layer.Base Model Msg
starter =
    { init = ( { widgets = [], budget = { tokens = 0, running = 0, waiting = 0 }, decisions = [], branch = Unread, core = Layer.unknown }, Cmd.none )
    , update = update
    , desktop = desktop
    , facts =
        \model ->
            { core = model.core
            , agents = { running = model.budget.running, needYou = List.length model.decisions }
            , branch =
                case model.branch of
                    OnBranch on ->
                        Just on.name

                    Unread ->
                        Nothing
            }
    , subscriptions =
        \_ ->
            Sub.batch
                [ Bus.on Bus.widgets GotWidgets
                , Bus.on Bus.budget GotBudget
                , Bus.on Bus.decisions GotDecisions
                , Git.gitStatusFeed (Encode.object []) GotStatus
                , Layer.listen GotCore
                ]
    }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotWidgets widgets ->
            ( { model | widgets = widgets }, Cmd.none )

        GotBudget budget ->
            ( { model | budget = budget }, Cmd.none )

        GotDecisions decisions ->
            ( { model | decisions = decisions }, Cmd.none )

        GotCore core ->
            ( { model | core = core }, Cmd.none )

        GotStatus value ->
            let
                upstream field =
                    Decode.oneOf [ Decode.at [ "upstream", field ] Decode.int, Decode.succeed 0 ]

                read =
                    Decode.map3 (\name ahead behind -> OnBranch { name = name, ahead = ahead, behind = behind })
                        (Decode.field "branch" Decode.string)
                        (upstream "ahead")
                        (upstream "behind")
            in
            ( { model | branch = Result.withDefault model.branch (Decode.decodeValue read value) }, Cmd.none )


desktop : Layer.Context -> Model -> Desktop.Desktop Msg
desktop context model =
    let
        has name =
            List.any (\hosted -> hosted.name == name) model.widgets

        widgetOr names title text =
            Maybe.withDefault (Drawn (Widget.column [ Widget.label title, Widget.muted text ])) (Maybe.map WidgetNamed (List.head (List.filter has names)))

        waiting =
            List.length model.decisions

        screens =
            List.filter (\hosted -> hosted.shape == Bus.Screen) model.widgets

        view id title icon shows =
            { id = id, title = title, icon = icon, mark = Unmarked, shows = shows }

        off =
            List.filter (\layered -> layered.scope /= Layer.Starter && (layered.state /= Layer.On || not (List.member layered.path context.applied))) context.stack

        layersFact =
            case ( context.mode, off ) of
                ( Layer.Safe, _ ) ->
                    [ "Safe mode" ]

                ( Layer.Full, [ layered ] ) ->
                    [ "A layer is off: " ++ layered.path ]

                ( Layer.Full, _ :: _ :: _ ) ->
                    [ String.fromInt (List.length off) ++ " layers off" ]

                ( Layer.Full, [] ) ->
                    []

        views =
            [ view "hints" "Keys" Widget.ListIcon (System Hints)
            , view "explorer" "Explorer" Widget.FolderIcon (WidgetNamed "IdeExplorer")
            , view "search" "Search" Widget.SearchIcon (widgetOr [ "Search" ] "Find in files" "Add demo/widgets/24-Search.elm to the project's widgets/ for find and replace in files.")
            , view "scm" "Source control" Widget.BranchIcon (widgetOr [ "SourceControl" ] "Source control" "Add a source control widget, such as demo/widgets/26-SourceControl.elm.")
            , view "terminal" "Terminal" Widget.TerminalIcon (Drawn Widget.terminalNew)
            , view "agent" "Agents" Widget.BotIcon (WidgetNamed "IdeAgents")
            , { id = "agents"
              , title = "Waiting for you"
              , icon = Widget.BotIcon
              , mark =
                    if waiting > 0 then
                        Dotted

                    else
                        Unmarked
              , shows = WidgetNamed "IdeReview"
              }
            , view "evidence" "Agent's evidence" Widget.BotIcon (System Evidence)
            , view "board" "Agents board" Widget.ChartIcon (Opens AgentsBoard)
            , view "threads" "Threads" Widget.HistoryIcon (System Threads)
            , view "problems" "Problems" Widget.FailureIcon (System Problems)
            , view "outline" "Outline" Widget.ListIcon (System Outline)
            , view "debug" "Run and debug" Widget.DebugIcon (widgetOr [ "Debugger" ] "Run and debug" "Add demo/widgets/29-Debugger.elm to debug over DAP.")
            , view "tests" "Tests" Widget.TestIcon (widgetOr [ "TestExplorer", "TestRunner" ] "Tests" "Add a test widget, such as TestExplorer or TestRunner.")
            , view "output" "Output" Widget.ListIcon (widgetOr [ "DevServer", "Build", "Requests" ] "No output" "The dev server's or the build's output shows here.")
            , view "timeline" "Timeline" Widget.HistoryIcon (widgetOr [ "Timeline" ] "Timeline" "Add demo/widgets/23-Timeline.elm for the active file's commits.")
            , view "widgets" "Widgets" Widget.DashboardIcon (WidgetNamed "IdeWidgets")
            , view "integrations" "Integrations" Widget.PlugIcon (widgetOr [ "Integrations" ] "Integrations" "Add demo/widgets/25-Integrations.elm to turn integrations on and off.")
            , view "gallery" "Widget gallery" Widget.DashboardIcon (Opens Gallery)
            ]

        empty =
            { grid = Nothing, size = 0, shown = Hidden }

        spaces =
            [ { name = "Code", tiling = Tiled Master Widget.Across, tiles = [ ViewTile "hints", ViewTile "explorer", ViewTile "terminal" ], takes = [ Files ] }
            , { name = "Agents", tiling = Tiled Master Widget.Across, tiles = [ ViewTile "agent", ViewTile "evidence", ViewTile "agents" ], takes = [ Reviews ] }
            , { name = "Screens"
              , tiling = Tiled Even Widget.Across
              , tiles = ViewTile "widgets" :: List.map (\hosted -> DocumentTile (Hosted hosted.name)) (List.take 1 (List.filter (\hosted -> hosted.name == "Overview") screens ++ screens))
              , takes = [ Screens, Places ]
              }
            , { name = "Checks", tiling = Tiled Dwindle Widget.Across, tiles = [ ViewTile "problems", ViewTile "scm", ViewTile "tests" ], takes = [] }
            ]

        fact id side rank icon text tip run =
            { id = id, side = side, rank = rank, shows = Fact { icon = icon, text = text, tip = tip, run = run } }

        led key run =
            ( [ Leader ], key, run )

        shifted key run =
            ( [ Leader, Shift ], key, run )

        resized key run =
            ( [ Leader, Alt ], key, run )

        ways =
            [ { letter = "h", arrow = "arrowleft", way = Leftward, words = "left" }
            , { letter = "j", arrow = "arrowdown", way = Downward, words = "down" }
            , { letter = "k", arrow = "arrowup", way = Upward, words = "up" }
            , { letter = "l", arrow = "arrowright", way = Rightward, words = "right" }
            ]

        bindings =
            ( [ Mod ], ";", Lead )
                :: List.concatMap
                    (\toward ->
                        [ led toward.letter (Arrange (FocusTile toward.way))
                        , led toward.arrow (Arrange (FocusTile toward.way))
                        , shifted toward.letter (Arrange (SwapTile toward.way))
                        , shifted toward.arrow (Arrange (SwapTile toward.way))
                        , resized toward.letter (Arrange (ResizeTile toward.way))
                        , resized toward.arrow (Arrange (ResizeTile toward.way))
                        ]
                    )
                    ways
                ++ List.concatMap (\space -> [ led (String.fromInt space) (Arrange (ShowSpace space)), shifted (String.fromInt space) (Arrange (SendToSpace space)) ]) (List.range 1 9)
                ++ [ led "enter" (Arrange PromoteTile)
                   , led " " (Arrange NextLayout)
                   , led "m" (Arrange ToggleMonocle)
                   , led "s" (Arrange TurnTiles)
                   , led "tab" (Arrange (StepTile 1))
                   , shifted "tab" (Arrange (StepTile -1))
                   , led "x" (Arrange CloseTile)
                   , led "t" (Arrange (Spawn "terminal"))
                   , led "o" (Arrange (NewTile ""))
                   , led "e" (Show "explorer")
                   , led "a" (Show "agent")
                   , led "w" (Show "agents")
                   , led "g" (Show "scm")
                   , led "/" (Show "search")
                   , led "b" (Open AgentsBoard)
                   , led "r" (Open NewestReview)
                   , led "d" (Arrange (Lay Dwindle))
                   , led "c" (Arrange (Lay Even))
                   , led "v" (Arrange (Lay Master))
                   ]

        commands =
            List.map (\( id, title, run ) -> { id = id, title = title, run = run, when = Always })
                (List.concatMap
                    (\toward ->
                        [ ( "tile-focus-" ++ toward.words, "Focus the tile " ++ toward.words, Arrange (FocusTile toward.way) )
                        , ( "tile-swap-" ++ toward.words, "Swap the tile " ++ toward.words, Arrange (SwapTile toward.way) )
                        , ( "tile-resize-" ++ toward.words, "Move the tile's edge " ++ toward.words, Arrange (ResizeTile toward.way) )
                        ]
                    )
                    ways
                    ++ List.concatMap (\space -> [ ( "space-" ++ String.fromInt space, "Show workspace " ++ String.fromInt space, Arrange (ShowSpace space) ), ( "send-" ++ String.fromInt space, "Send the tile to workspace " ++ String.fromInt space, Arrange (SendToSpace space) ) ]) (List.range 1 9)
                    ++ [ ( "tile-promote", "Make the tile the master", Arrange PromoteTile )
                       , ( "tile-layout-next", "Next layout", Arrange NextLayout )
                       , ( "tile-monocle", "Monocle: one tile at a time", Arrange ToggleMonocle )
                       , ( "tile-turn", "Turn the layout the other way", Arrange TurnTiles )
                       , ( "tile-next", "Focus the next tile", Arrange (StepTile 1) )
                       , ( "tile-previous", "Focus the previous tile", Arrange (StepTile -1) )
                       , ( "tile-close", "Close the tile", Arrange CloseTile )
                       , ( "tile-terminal", "Open a terminal in a new tile", Arrange (Spawn "terminal") )
                       , ( "tile-new", "Open a file in a new tile", Arrange (NewTile "") )
                       , ( "tile-explorer", "Show the Explorer", Show "explorer" )
                       , ( "tile-agent", "Show the agents", Show "agent" )
                       , ( "tile-waiting", "Show what waits for you", Show "agents" )
                       , ( "tile-scm", "Show Source control", Show "scm" )
                       , ( "tile-search", "Show Search", Show "search" )
                       , ( "tile-board", "Open the agents board", Open AgentsBoard )
                       , ( "tile-review", "Open the newest change for review", Open NewestReview )
                       , ( "tile-dwindle", "Layout: dwindle", Arrange (Lay Dwindle) )
                       , ( "tile-columns", "Layout: columns or rows", Arrange (Lay Even) )
                       , ( "tile-master", "Layout: master and stack", Arrange (Lay Master) )
                       , ( "tile-evidence", "Show the agent's evidence", Show "evidence" )
                       , ( "tile-problems", "Show Problems", Show "problems" )
                       , ( "tile-tests", "Show Tests", Show "tests" )
                       , ( "tile-debug", "Show Run and debug", Show "debug" )
                       , ( "tile-output", "Show Output", Show "output" )
                       , ( "tile-outline", "Show the Outline", Show "outline" )
                       , ( "tile-widgets", "Show the widget list", Show "widgets" )
                       , ( "tile-gallery", "Open the widget gallery", Open Gallery )
                       , ( "tile-threads", "Show the Ask threads", Show "threads" )
                       , ( "tile-keys", "Show the keys", Show "hints" )
                       ]
                )
    in
    { views = views
    , layouts = [ { name = "Tiles", frame = { rail = [], foot = [], left = empty, right = empty, bottom = empty, center = Tiles spaces } } ]
    , status =
        [ { id = "spaces", side = Leading, rank = 0, shows = Indicator Workspaces }
        , { id = "tiling", side = Leading, rank = 1, shows = Indicator TileLayout }
        , { id = "focused", side = Leading, rank = 2, shows = Indicator TileTitle }
        , if model.budget.running > 0 then
            fact "running" Trailing 0 (Just Widget.RunningIcon) (String.fromInt model.budget.running ++ " running") "Agents at work" (Just (Show "agent"))

          else
            fact "running" Trailing 0 (Just Widget.BotIcon) "Agents" "The agents' tile: give them a goal" (Just (Show "agent"))
        ]
            ++ (if waiting > 0 then
                    [ fact "waiting"
                        Trailing
                        1
                        (Just Widget.AttentionIcon)
                        (String.fromInt waiting
                            ++ (if waiting == 1 then
                                    " needs you"

                                else
                                    " need you"
                               )
                        )
                        "Questions, changes and calls waiting for you"
                        (Just (Show "agents"))
                    ]

                else
                    []
               )
            ++ [ fact "branch"
            Trailing
            2
            (Just Widget.BranchIcon)
            (case model.branch of
                OnBranch on ->
                    on.name

                Unread ->
                    ""
            )
            "The branch of the project's checkout"
            (Just (Show "scm"))
        , { id = "problems", side = Trailing, rank = 3, shows = Indicator OpenProblems }
        , { id = "commands", side = Trailing, rank = 4, shows = Indicator Commands }
        , { id = "queue", side = Trailing, rank = 5, shows = Indicator QueueCount }
        , { id = "core", side = Trailing, rank = 6, shows = Indicator CoreConnection }
        , { id = "bell", side = Trailing, rank = 7, shows = Indicator NoticeBell }
        ]
            ++ List.map (\text -> fact "layers" Leading 3 (Just Widget.AttentionIcon) text "The workspace program's layers: which are off, and why" Nothing) layersFact
    , commands = commands
    , keys = List.map (\( modifiers, key, run ) -> { chord = { key = key, modifiers = modifiers }, run = run, when = Always }) bindings
    , rules = [ { on = ChangeStaged, run = Open NewestReview } ]
    , header = []
    }
