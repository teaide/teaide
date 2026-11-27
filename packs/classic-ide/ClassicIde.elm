module ClassicIde exposing (Model, Msg, main, starter)

{-| The Classic IDE workspace pack: the IDE of docs/research/visual.md as a desktop, and the starter of the workspace program (docs/os.md §2): the layers of the organization, teams, the role, the project and the person apply over `starter`, and `main` is the starter alone (safe mode, and the fallback when no stack builds). It declares what can be placed (views), three named layouts that place them (Code, Review, Screens), the status bar, the header, the palette's commands and the key bindings; the shell draws them and keeps the person's arrangement (sizes, shown docks, open documents) on top. The views' content lives in the pack's widgets (IdeExplorer, IdeAgents, IdeReview, IdeWidgets), in whichever project widgets exist (Search, SourceControl, Problems, TestExplorer…), found through Bus.widgets, and in the shell's own places: the agents board, the gallery of widget cards and the projects open as documents, the Ask threads sit in the bottom panel.
-}

import Action exposing (Action(..), Ref(..))
import Bus
import Desktop exposing (Center(..), Grid(..), HeaderItem(..), Indicator(..), Mark(..), Modifier(..), Shown(..), Shows(..), Side(..), StatusShows(..), System(..), When(..))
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
    , staged : List Bus.Staged
    , pulls : List Bus.Pull
    , branch : Branch
    , project : String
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
    | GotStaged (List Bus.Staged)
    | GotPulls (List Bus.Pull)
    | GotStatus Decode.Value
    | GotRemotes Decode.Value
    | GotCore Layer.Core


main : Live.Program Model Msg (Desktop.Desktop Msg)
main =
    Layer.program starter []


starter : Layer.Base Model Msg
starter =
    { init = ( { widgets = [], budget = { tokens = 0, running = 0, waiting = 0 }, decisions = [], staged = [], pulls = [], branch = Unread, project = "Project", core = Layer.unknown }, Cmd.none )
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
                , Bus.on Bus.staged GotStaged
                , Bus.on Bus.pulls GotPulls
                , Git.gitStatusFeed (Encode.object []) GotStatus
                , Git.gitRemotesFeed (Encode.object []) GotRemotes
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

        GotStaged staged ->
            ( { model | staged = staged }, Cmd.none )

        GotPulls pulls ->
            ( { model | pulls = pulls }, Cmd.none )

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

        GotRemotes value ->
            let
                named url =
                    String.replace ".git" "" (Maybe.withDefault url (List.head (List.reverse (String.split "/" url))))

                first =
                    Decode.field "remotes" (Decode.index 0 (Decode.field "url" Decode.string))
            in
            ( { model | project = Result.withDefault model.project (Result.map named (Decode.decodeValue first value)) }, Cmd.none )


desktop : Layer.Context -> Model -> Desktop.Desktop Msg
desktop context model =
    let
        has name =
            List.any (\hosted -> hosted.name == name) model.widgets

        firstOf names =
            List.head (List.filter has names)

        widgetOr names hint =
            Maybe.withDefault (Drawn (Widget.column [ Widget.label hint.title, Widget.muted hint.text ])) (Maybe.map WidgetNamed (firstOf names))

        hinted title text =
            { title = title, text = text }

        waiting =
            List.length model.decisions

        built =
            List.length (List.filter (\hosted -> hosted.built == Bus.Healthy) model.widgets)

        screens =
            List.filter (\hosted -> hosted.shape == Bus.Screen) model.widgets

        pending =
            List.filter (\change -> change.verdict == Bus.Pending) model.staged

        view id title icon shows =
            { id = id, title = title, icon = icon, mark = Unmarked, shows = shows }

        scopeName scope =
            case scope of
                Layer.Starter ->
                    "Starter"

                Layer.Org ->
                    "Organization"

                Layer.Team name ->
                    "Team " ++ name

                Layer.Role name ->
                    "Role " ++ name

                Layer.Project ->
                    "Project"

                Layer.Person ->
                    "Person"

                Layer.PersonHere ->
                    "Person, this project"

        fileName path =
            Maybe.withDefault path (List.head (List.reverse (String.split "/" path)))

        standing layered =
            case ( layered.state, List.member layered.path context.applied || layered.scope == Layer.Starter ) of
                ( Layer.Off Layer.SafeMode, _ ) ->
                    Just "off: safe mode"

                ( Layer.Off (Layer.Broken _), _ ) ->
                    Just "off: does not build"

                ( Layer.Off (Layer.Above below), _ ) ->
                    Just ("off: " ++ fileName below ++ " under it does not build")

                ( Layer.Kept _, True ) ->
                    Just "last good version: the file does not build"

                ( _, False ) ->
                    Just "off in this window: safe mode"

                ( Layer.On, True ) ->
                    Nothing

        reports =
            List.filterMap
                (\layered ->
                    case layered.state of
                        Layer.Kept report ->
                            Just ( layered, report )

                        Layer.Off (Layer.Broken report) ->
                            Just ( layered, report )

                        _ ->
                            Nothing
                )
                context.stack

        layersView =
            Widget.column
                (Widget.label "Layers, from the starter up"
                    :: List.map
                        (\layered ->
                            Widget.row
                                { icon =
                                    Just
                                        (case standing layered of
                                            Nothing ->
                                                Widget.SuccessIcon

                                            Just _ ->
                                                Widget.AttentionIcon
                                        )
                                , title = scopeName layered.scope
                                , detail = layered.path
                                , meta = Maybe.withDefault "on" (standing layered)
                                , pick = Widget.Unpicked
                                , run = Just (Open (File layered.path))
                                }
                        )
                        context.stack
                    ++ List.concatMap
                        (\( layered, report ) ->
                            [ Widget.notification Widget.Error (scopeName layered.scope ++ " layer: " ++ fileName layered.path ++ " does not build") "The compiler's report follows; save the file again once it is fixed."
                            , Widget.code report
                            ]
                        )
                        reports
                    ++ (if context.mode == Layer.Safe then
                            [ Widget.muted "TeaIDE runs in safe mode: only the starter applies. Start it without --safe to bring the layers back." ]

                        else
                            []
                       )
                )

        offLayers =
            List.filter (\layered -> standing layered /= Nothing) context.stack

        layersFact =
            case ( reports, offLayers, context.mode ) of
                ( ( layered, _ ) :: _, _, _ ) ->
                    Just (scopeName layered.scope ++ " layer does not build")

                ( [], _, Layer.Safe ) ->
                    Just "Safe mode"

                ( [], [ layered ], Layer.Full ) ->
                    Just (scopeName layered.scope ++ " layer off")

                ( [], _ :: _ :: _, Layer.Full ) ->
                    Just (String.fromInt (List.length offLayers) ++ " layers off")

                ( [], [], Layer.Full ) ->
                    Nothing

        settings =
            Widget.column
                [ Widget.label "Workspace pack"
                , Widget.muted "Classic IDE, from packs/classic-ide, is the starter of your workspace program: the organization's, your team's, the project's and your own layers apply over it (Show the workspace layers). Your sizes, docks and open documents are kept for you, apart from the code."
                , Widget.label "Layouts"
                , Widget.line
                    [ Widget.act (Switch "Code") "Code"
                    , Widget.act (Switch "Review") "Review"
                    , Widget.act (Switch "Screens") "Screens"
                    ]
                ]

        views =
            [ view "explorer" "Explorer" Widget.FolderIcon (WidgetNamed "IdeExplorer")
            , view "search" "Search" Widget.SearchIcon (widgetOr [ "Search" ] (hinted "Find in files" "Add demo/widgets/24-Search.elm to the project's widgets/ for find and replace in files."))
            , view "scm" "Source control" Widget.BranchIcon (widgetOr [ "SourceControl" ] (hinted "Source control" "Add a source control widget, such as demo/widgets/26-SourceControl.elm."))
            , { id = "agents"
              , title = "Agents"
              , icon = Widget.BotIcon
              , mark =
                    if waiting > 0 then
                        Dotted

                    else
                        Unmarked
              , shows = WidgetNamed "IdeReview"
              }
            , view "debug" "Run and debug" Widget.DebugIcon (widgetOr [ "Debugger" ] (hinted "Run and debug" "Add demo/widgets/29-Debugger.elm to debug over DAP."))
            , view "tests" "Tests" Widget.TestIcon (widgetOr [ "TestExplorer", "TestRunner" ] (hinted "Tests" "Add a test widget, such as TestExplorer or TestRunner."))
            , view "widgets" "Widgets" Widget.DashboardIcon (WidgetNamed "IdeWidgets")
            , view "integrations" "Integrations" Widget.PlugIcon (widgetOr [ "Integrations" ] (hinted "Integrations" "Add demo/widgets/25-Integrations.elm to turn integrations on and off."))
            , view "settings" "Settings" Widget.SettingsIcon (Drawn settings)
            , view "problems" "Problems" Widget.FailureIcon (System Problems)
            , view "project-problems" "Project problems" Widget.FailureIcon (widgetOr [ "Problems", "Build" ] (hinted "Project problems" "Add demo/widgets/29-Problems.elm to check every source file, or the Build widget on an OCaml project."))
            , view "outline" "Outline" Widget.ListIcon (System Outline)
            , view "terminal" "Terminal" Widget.TerminalIcon (Drawn Widget.terminalNew)
            , view "test-runs" "Tests" Widget.TestIcon (widgetOr [ "TestRunner", "TestExplorer" ] (hinted "Tests" "Add a test widget, such as TestExplorer or TestRunner."))
            , view "output" "Output" Widget.ListIcon (widgetOr [ "DevServer", "Build", "Requests" ] (hinted "No output" "The dev server's or the build's output shows here."))
            , view "timeline" "Timeline" Widget.HistoryIcon (widgetOr [ "Timeline" ] (hinted "Timeline" "Add demo/widgets/23-Timeline.elm for the active file's commits."))
            , view "agent" "Agents" Widget.BotIcon (WidgetNamed "IdeAgents")
            , view "evidence" "Agent" Widget.BotIcon (System Evidence)
            , view "board" "Agents board" Widget.ChartIcon (Opens AgentsBoard)
            , view "threads" "Threads" Widget.HistoryIcon (System Threads)
            , view "workspace" "Workspace" Widget.SettingsIcon (Drawn layersView)
            ]

        rail =
            [ "explorer", "search", "scm", "agents", "board", "debug", "tests", "widgets" ]

        foot =
            [ "integrations", "settings" ]

        documents =
            [ "board" ]

        sidebar shown =
            Stack [] shown (List.filter (\id -> id /= shown && not (List.member id documents)) (rail ++ foot))

        left shown =
            { grid = Just (sidebar shown), size = 272, shown = Shown }

        outlined shown =
            { grid = Just (Split Widget.Down ( 3, sidebar shown ) ( 2, Stack [] "outline" [] ) []), size = 272, shown = Shown }

        projectProblems =
            Maybe.withDefault [] (Maybe.map (\_ -> [ "project-problems" ]) (firstOf [ "Problems", "Build" ]))

        bottom =
            { grid = Just (Stack ("problems" :: projectProblems) "terminal" [ "test-runs", "output", "timeline", "threads", "workspace" ]), size = 216, shown = Shown }

        branchName =
            case model.branch of
                OnBranch on ->
                    on.name

                Unread ->
                    ""

        compact count =
            if count >= 1000 then
                String.fromInt (count // 1000) ++ "." ++ String.fromInt (modBy 10 (count // 100)) ++ "k"

            else
                String.fromInt count

        fact id side rank icon text tip run =
            { id = id, side = side, rank = rank, shows = Fact { icon = icon, text = text, tip = tip, run = run } }
    in
    { views = views
    , layouts =
        [ { name = "Code"
          , frame = { rail = rail, foot = foot, left = outlined "explorer", right = Desktop.dock 400 [ "agent", "evidence" ], bottom = bottom, center = Documents [] }
          }
        , { name = "Review"
          , frame =
                { rail = rail
                , foot = foot
                , left = left "agents"
                , right = Desktop.dock 400 [ "evidence", "agent" ]
                , bottom = Desktop.hidden bottom
                , center =
                    Documents
                        (List.take 1
                            (List.map (\change -> Review change.id) (List.reverse pending)
                                ++ List.map (\pull -> Review pull.pull) (List.filter (\pull -> pull.standing == "waiting") model.pulls)
                            )
                        )
                }
          }
        , { name = "Screens"
          , frame =
                { rail = rail
                , foot = foot
                , left = left "widgets"
                , right = Desktop.hidden (Desktop.dock 400 [ "agent", "evidence" ])
                , bottom = Desktop.hidden bottom
                , center = Documents (List.map (\hosted -> Hosted hosted.name) (List.take 1 (List.filter (\hosted -> hosted.name == "Overview") screens ++ screens)))
                }
          }
        ]
    , status =
        [ fact "branch" Leading 0 (Just Widget.BranchIcon) branchName "The branch of the project's checkout" (Just (Show "scm"))
        , fact "sync"
            Leading
            1
            (Just Widget.SyncIcon)
            (case model.branch of
                OnBranch on ->
                    "↓" ++ String.fromInt on.behind ++ " ↑" ++ String.fromInt on.ahead

                Unread ->
                    ""
            )
            "Commits behind and ahead of the upstream"
            (Just (Show "scm"))
        , { id = "problems", side = Leading, rank = 2, shows = Indicator OpenProblems }
        , fact "running"
            Leading
            3
            (Just
                (if model.budget.running > 0 then
                    Widget.RunningIcon

                 else
                    Widget.NotRunIcon
                )
            )
            (String.fromInt model.budget.running ++ " running") "Agents at work" (Just (Show "agent"))
        , fact "waiting"
            Leading
            4
            (Just
                (if waiting > 0 then
                    Widget.AttentionIcon

                 else
                    Widget.CheckIcon
                )
            )
            (String.fromInt waiting
                ++ (if waiting == 1 then
                        " needs you"

                    else
                        " need you"
                   )
            )
            "Questions, changes and calls waiting for you"
            (Just (Show "agents"))
        , { id = "cursor", side = Trailing, rank = 0, shows = Indicator CursorPosition }
        , { id = "encoding", side = Trailing, rank = 1, shows = Indicator FileEncoding }
        , { id = "language", side = Trailing, rank = 2, shows = Indicator FileLanguage }
        , fact "widgets" Trailing 3 (Just Widget.DashboardIcon) (String.fromInt built ++ " widgets live") "Widgets that build and draw" (Just (Show "widgets"))
        , fact "tokens" Trailing 4 (Just Widget.MeterIcon) (compact model.budget.tokens ++ " tokens") (String.fromInt model.budget.tokens ++ " tokens the agents spent") Nothing
        , { id = "core", side = Trailing, rank = 5, shows = Indicator CoreConnection }
        , { id = "bell", side = Trailing, rank = 6, shows = Indicator NoticeBell }
        ]
            ++ Maybe.withDefault [] (Maybe.map (\text -> [ fact "layers" Leading 5 (Just Widget.AttentionIcon) text "The workspace program's layers: which are off, and why" (Just (Show "workspace")) ]) layersFact)
    , commands =
        List.map (\( id, title, run ) -> { id = id, title = title, run = run, when = Always })
            [ ( "layout-code", "Switch to the Code layout", Switch "Code" )
            , ( "layout-review", "Switch to the Review layout", Switch "Review" )
            , ( "layout-screens", "Switch to the Screens layout", Switch "Screens" )
            , ( "show-explorer", "Show the Explorer", Show "explorer" )
            , ( "show-search", "Show Search", Show "search" )
            , ( "show-scm", "Show Source control", Show "scm" )
            , ( "show-agents", "Show the agents' review", Show "agents" )
            , ( "show-debug", "Show Run and debug", Show "debug" )
            , ( "show-tests", "Show Tests", Show "tests" )
            , ( "show-widget-list", "Show the widget list", Show "widgets" )
            , ( "show-integrations", "Show Integrations", Show "integrations" )
            , ( "show-settings", "Show Settings", Show "settings" )
            , ( "show-problems", "Show Problems", Show "problems" )
            , ( "show-output", "Show Output", Show "output" )
            , ( "show-agent-pane", "Show the agent pane", Show "agent" )
            , ( "show-evidence", "Show the agent's evidence", Show "evidence" )
            , ( "show-workspace", "Show the workspace layers", Show "workspace" )
            , ( "toggle-side-bar", "Toggle the side bar", Toggle "left" )
            , ( "toggle-panel", "Toggle the bottom panel", Toggle "bottom" )
            , ( "toggle-agent-pane", "Toggle the agent pane", Toggle "right" )
            , ( "toggle-terminal", "Toggle the terminal", Toggle "terminal" )
            , ( "open-board", "Open the agents board", Open AgentsBoard )
            , ( "open-gallery", "Open the widget gallery", Open Gallery )
            , ( "find-command", "Run a command", Palette ">" )
            ]
    , keys =
        List.map (\( modifiers, key, run ) -> { chord = { key = key, modifiers = modifiers }, run = run, when = Always })
            [ ( [ Mod ], "b", Toggle "left" )
            , ( [ Mod ], "j", Toggle "bottom" )
            , ( [ Mod, Alt ], "b", Toggle "right" )
            , ( [ Mod ], "`", Toggle "terminal" )
            , ( [ Mod, Shift ], "e", Show "explorer" )
            , ( [ Mod, Shift ], "g", Show "scm" )
            , ( [ Mod, Shift ], "d", Show "debug" )
            , ( [ Mod, Shift ], "m", Show "problems" )
            ]
    , rules = []
    , header =
        [ Menu
            { id = "project"
            , icon = Widget.FolderIcon
            , text = model.project
            , items = [ ( "Show the Explorer", Show "explorer" ), ( "Find a file", Palette "" ), ( "Find in files", Show "search" ), ( "Projects and hosts", Open Projects ) ]
            }
        , Menu
            { id = "branch"
            , icon = Widget.BranchIcon
            , text =
                if String.isEmpty branchName then
                    "No branch"

                else
                    branchName
            , items = [ ( "Source control", Show "scm" ), ( "Run a command", Palette ">" ) ]
            }
        , CommandCentre
        , LayoutMenu
        , ReviewQueue
        , NoticePanel
        , People
        ]
    }
