module ClassicIde exposing (main)

{-| The Classic IDE workspace pack: the IDE of docs/research/visual.md as a desktop. It declares what can be placed (views), three named layouts that place them (Code, Review, Screens), the status bar and the header; the shell draws them and keeps the person's arrangement (sizes, shown docks, open documents) on top. The views' content lives in the pack's widgets (IdeExplorer, IdeAgents, IdeReview, IdeWidgets), in whichever project widgets exist (Search, SourceControl, Problems, TestExplorer…), found through Bus.widgets, and in the shell's own places: the agents board, the gallery of widget cards and the projects open as documents, the Ask threads sit in the bottom panel.
-}

import Action exposing (Action(..), Ref(..))
import Bus
import Desktop exposing (Center(..), Grid(..), HeaderItem(..), Indicator(..), Mark(..), Shown(..), Shows(..), Side(..), StatusShows(..), System(..))
import Git
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Widget


type alias Model =
    { widgets : List Bus.Hosted
    , budget : Bus.Budget
    , decisions : List Bus.Decision
    , staged : List Bus.Staged
    , branch : Branch
    , project : String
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
    | GotStatus Decode.Value
    | GotRemotes Decode.Value


main : Live.Program Model Msg (Desktop.Desktop Msg)
main =
    Live.program
        { init = ( { widgets = [], budget = { tokens = 0, running = 0, waiting = 0 }, decisions = [], staged = [], branch = Unread, project = "Project" }, Cmd.none )
        , update = update
        , view = desktop
        , subscriptions =
            \_ ->
                Sub.batch
                    [ Bus.on Bus.widgets GotWidgets
                    , Bus.on Bus.budget GotBudget
                    , Bus.on Bus.decisions GotDecisions
                    , Bus.on Bus.staged GotStaged
                    , Git.gitStatusFeed (Encode.object []) GotStatus
                    , Git.gitRemotesFeed (Encode.object []) GotRemotes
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


desktop : Model -> Desktop.Desktop Msg
desktop model =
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

        settings =
            Widget.column
                [ Widget.label "Workspace pack"
                , Widget.muted "Classic IDE, from packs/classic-ide. Its layouts and the views they place are Elm the core interprets; your sizes, docks and open documents are kept for you, apart from the code."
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
            , view "outline" "Outline" Widget.ListIcon (System Outline)
            , view "terminal" "Terminal" Widget.TerminalIcon (Drawn Widget.terminalNew)
            , view "test-runs" "Tests" Widget.TestIcon (widgetOr [ "TestRunner", "TestExplorer" ] (hinted "Tests" "Add a test widget, such as TestExplorer or TestRunner."))
            , view "output" "Output" Widget.ListIcon (widgetOr [ "DevServer", "Build", "Requests" ] (hinted "No output" "The dev server's or the build's output shows here."))
            , view "timeline" "Timeline" Widget.HistoryIcon (widgetOr [ "Timeline" ] (hinted "Timeline" "Add demo/widgets/23-Timeline.elm for the active file's commits."))
            , view "agent" "Agents" Widget.BotIcon (WidgetNamed "IdeAgents")
            , view "evidence" "Agent" Widget.BotIcon (System Evidence)
            , view "board" "Agents board" Widget.ChartIcon (Opens AgentsBoard)
            , view "threads" "Threads" Widget.HistoryIcon (System Threads)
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

        bottom =
            { grid = Just (Stack [ "problems" ] "terminal" [ "test-runs", "output", "timeline", "threads" ]), size = 216, shown = Shown }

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
                , center = Documents (List.map (\change -> Review change.id) (List.take 1 (List.reverse pending)))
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
        , fact "running" Leading 3 (Just Widget.RunningIcon) (String.fromInt model.budget.running ++ " running") "Agents at work" (Just (Show "agent"))
        , fact "waiting"
            Leading
            4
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
        , { id = "cursor", side = Trailing, rank = 0, shows = Indicator CursorPosition }
        , { id = "encoding", side = Trailing, rank = 1, shows = Indicator FileEncoding }
        , { id = "language", side = Trailing, rank = 2, shows = Indicator FileLanguage }
        , fact "widgets" Trailing 3 (Just Widget.DashboardIcon) (String.fromInt built ++ " widgets live") "Widgets that build and draw" (Just (Show "widgets"))
        , fact "tokens" Trailing 4 (Just Widget.MeterIcon) (compact model.budget.tokens ++ " tokens") (String.fromInt model.budget.tokens ++ " tokens the agents spent") Nothing
        , { id = "core", side = Trailing, rank = 5, shows = Indicator CoreConnection }
        , { id = "bell", side = Trailing, rank = 6, shows = Indicator NoticeBell }
        ]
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
