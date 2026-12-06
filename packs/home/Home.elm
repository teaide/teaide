module Home exposing (Model, Msg, main, starter)

{-| The Home workspace pack, TeaIDE OS's home screen (docs/home.md §1): a dock of apps at the bottom and pages of live widgets above it, right to left. The first page is the prompt and nothing else until an agent needs the person, when its decision card rises in the middle; the next pages hold the agents as live activities and the project's widgets, flowed onto full pages by `Desktop.paged`. Every icon and widget opens its app full screen under a bar with Home (⌘Esc) and the switcher (⌥Tab). It is a starter of the workspace program like the Classic IDE, Tiled and Live tiles packs, and the default for a new person: the layers of the organization, the team, the project and the person apply over `starter`. Its views reuse the Live tiles pack's: the Classic IDE pack's widgets and the project's.
-}

import Action exposing (Action(..), Arrangement(..), Ref(..))
import Bus
import Desktop exposing (Center(..), HeaderItem(..), Indicator(..), Mark(..), Pin(..), Shown(..), Shows(..), Side(..), StatusShows(..), System(..), When(..))
import Git
import Json.Decode as Decode
import Json.Encode as Encode
import Layer
import Live
import Tests
import Widget exposing (TileSize(..))


type alias Model =
    { widgets : List Bus.Hosted
    , budget : Bus.Budget
    , decisions : List Bus.Decision
    , goals : List Bus.Goal
    , checkout : Checkout
    , tests : Testing
    , core : Layer.Core
    }


{-| What the project's checkout is: not read yet, or on a branch, how far from its upstream, and the paths changed in the working tree.
-}
type Checkout
    = Unread
    | OnBranch { name : String, upstream : Upstream, changed : List String }


{-| Where the branch stands against the branch it tracks.
-}
type Upstream
    = Untracked
    | Tracking { name : String, ahead : Int, behind : Int }
    | Gone String


{-| The project's last test run, if any: still running, or finished with its counts.
-}
type Testing
    = Unlisted
    | NeverRan
    | Running { passed : Int, failed : Int }
    | Finished { passed : Int, failed : Int, skipped : Int }


type Msg
    = GotWidgets (List Bus.Hosted)
    | GotBudget Bus.Budget
    | GotDecisions (List Bus.Decision)
    | GotGoals (List Bus.Goal)
    | GotStatus Decode.Value
    | GotRuns Decode.Value
    | GotCore Layer.Core


main : Live.Program Model Msg (Desktop.Desktop Msg)
main =
    Layer.program starter []


starter : Layer.Base Model Msg
starter =
    { init = ( { widgets = [], budget = { tokens = 0, running = 0, waiting = 0 }, decisions = [], goals = [], checkout = Unread, tests = Unlisted, core = Layer.unknown }, Cmd.none )
    , update = update
    , desktop = desktop
    , facts =
        \model ->
            { core = model.core
            , agents = { running = model.budget.running, needYou = List.length model.decisions }
            , branch =
                case model.checkout of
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
                , Bus.on Bus.goals GotGoals
                , Git.gitStatusFeed (Encode.object []) GotStatus
                , Tests.testsRunsFeed (Encode.object []) GotRuns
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

        GotGoals goals ->
            ( { model | goals = goals }, Cmd.none )

        GotCore core ->
            ( { model | core = core }, Cmd.none )

        GotStatus value ->
            let
                tracked =
                    Decode.field "state" Decode.string
                        |> Decode.andThen
                            (\state ->
                                if state == "gone" then
                                    Decode.map Gone (Decode.field "name" Decode.string)

                                else
                                    Decode.map3 (\name ahead behind -> Tracking { name = name, ahead = ahead, behind = behind })
                                        (Decode.field "name" Decode.string)
                                        (Decode.oneOf [ Decode.field "ahead" Decode.int, Decode.succeed 0 ])
                                        (Decode.oneOf [ Decode.field "behind" Decode.int, Decode.succeed 0 ])
                            )

                read =
                    Decode.map3 (\name upstream changed -> OnBranch { name = name, upstream = upstream, changed = changed })
                        (Decode.field "branch" Decode.string)
                        (Decode.oneOf [ Decode.field "upstream" (Decode.map (Maybe.withDefault Untracked) (Decode.nullable tracked)), Decode.succeed Untracked ])
                        (Decode.oneOf [ Decode.field "files" (Decode.list (Decode.field "path" Decode.string)), Decode.succeed [] ])
            in
            ( { model | checkout = Result.withDefault model.checkout (Decode.decodeValue read value) }, Cmd.none )

        GotRuns value ->
            let
                run =
                    Decode.map4
                        (\state passed failed skipped ->
                            if state == "running" || state == "watching" then
                                Running { passed = passed, failed = failed }

                            else
                                Finished { passed = passed, failed = failed, skipped = skipped }
                        )
                        (Decode.field "state" Decode.string)
                        (Decode.field "passed" Decode.int)
                        (Decode.field "failed" Decode.int)
                        (Decode.oneOf [ Decode.field "skipped" Decode.int, Decode.succeed 0 ])

                read =
                    Decode.field "runs" (Decode.map (Maybe.withDefault NeverRan << List.head) (Decode.list run))
            in
            ( { model | tests = Result.withDefault model.tests (Decode.decodeValue read value) }, Cmd.none )


desktop : Layer.Context -> Model -> Desktop.Desktop Msg
desktop context model =
    let
        has name =
            List.any (\hosted -> hosted.name == name) model.widgets

        widgetOr names title text =
            Maybe.withDefault (Drawn (Widget.column [ Widget.label title, Widget.muted text ])) (Maybe.map WidgetNamed (List.head (List.filter has names)))

        shipped names own =
            WidgetNamed (Maybe.withDefault own (List.head (List.filter has names)))

        waiting =
            List.length model.decisions

        screens =
            List.filter
                (\hosted ->
                    hosted.shape
                        == Bus.Screen
                        && (case hosted.built of
                                Bus.Healthy ->
                                    True

                                Bus.Building ->
                                    True

                                Bus.Waiting _ ->
                                    True

                                Bus.Broken ->
                                    False

                                Bus.Gone _ ->
                                    False

                                Bus.Elsewhere _ ->
                                    False
                           )
                )
                model.widgets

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

        plural count one many =
            String.fromInt count
                ++ " "
                ++ (if count == 1 then
                        one

                    else
                        many
                   )

        git =
            case model.checkout of
                Unread ->
                    Drawn (Widget.liveTile { badge = Nothing, faces = [] } (Widget.column [ Widget.label "Source control", Widget.skeleton 2 ]))

                OnBranch on ->
                    let
                        travel =
                            case on.upstream of
                                Untracked ->
                                    "No upstream"

                                Gone name ->
                                    name ++ " is gone"

                                Tracking far ->
                                    case ( far.ahead, far.behind ) of
                                        ( 0, 0 ) ->
                                            "Up to date with " ++ far.name

                                        ( ahead, 0 ) ->
                                            "↑" ++ String.fromInt ahead ++ " ahead of " ++ far.name

                                        ( 0, behind ) ->
                                            "↓" ++ String.fromInt behind ++ " behind " ++ far.name

                                        ( ahead, behind ) ->
                                            "↑" ++ String.fromInt ahead ++ " ↓" ++ String.fromInt behind ++ " · " ++ far.name

                        changes =
                            if List.isEmpty on.changed then
                                "Working tree clean"

                            else
                                plural (List.length on.changed) "change" "changes"

                        named path =
                            Maybe.withDefault path (List.head (List.reverse (String.split "/" path)))

                        files =
                            List.map (\path -> Widget.row { icon = Just Widget.DocumentIcon, title = named path, detail = path, meta = "", pick = Widget.Unpicked, run = Just (Open (File path)) }) on.changed

                        summary =
                            case on.changed of
                                [] ->
                                    Widget.column [ Widget.label on.name, Widget.muted "Working tree clean", Widget.muted travel ]

                                _ ->
                                    Widget.column [ Widget.label on.name, Widget.muted (plural (List.length on.changed) "file changed" "files changed"), Widget.muted travel ]
                    in
                    Drawn
                        (Widget.liveTile
                            { badge =
                                if List.isEmpty on.changed then
                                    Nothing

                                else
                                    Just (List.length on.changed)
                            , faces =
                                [ ( Small, [ Widget.label on.name ] )
                                , ( Medium, [ summary ] )
                                , ( Wide, [ summary ] )
                                , ( Large, [ Widget.column (summary :: List.map (\path -> Widget.muted (named path)) (List.take 8 on.changed)) ] )
                                ]
                            }
                            (Widget.column
                                (Widget.paneBar [ Widget.iconButton Widget.BranchIcon "Source control" (Show "scm") ]
                                    :: Widget.column [ Widget.label on.name, Widget.muted (String.join " · " (List.filter (not << String.isEmpty) [ changes, travel ])) ]
                                    :: files
                                )
                            )
                        )

        testing =
            let
                counts passed failed =
                    [ Widget.tonedStat
                        (if failed > 0 then
                            Widget.Danger

                         else
                            Widget.Normal
                        )
                        "failed"
                        (String.fromInt failed)
                    , Widget.stat "passed" (String.fromInt passed)
                    ]

                said =
                    case model.tests of
                        Unlisted ->
                            [ Widget.label "Tests", Widget.skeleton 1 ]

                        NeverRan ->
                            [ Widget.label "No test run yet", Widget.muted "Runs from the terminal show here" ]

                        Running run ->
                            counts run.passed run.failed ++ [ Widget.muted "Running…" ]

                        Finished run ->
                            counts run.passed run.failed
                                ++ [ Widget.muted
                                        (if run.failed > 0 then
                                            "Last run failed"

                                         else if run.skipped > 0 then
                                            "Last run passed · " ++ String.fromInt run.skipped ++ " skipped"

                                         else
                                            "Last run passed"
                                        )
                                   ]
            in
            Drawn
                (Widget.liveTile
                    { badge = Nothing
                    , faces = [ ( Medium, [ Widget.column said ] ), ( Wide, [ Widget.column said ] ), ( Large, [ Widget.column said ] ) ]
                    }
                    (Widget.column (Widget.paneBar [ Widget.iconButton Widget.TerminalIcon "Open the terminal" (Show "terminal") ] :: said))
                )

        views =
            [ view "explorer" "Editor" Widget.FolderIcon (WidgetNamed "IdeExplorer")
            , view "search" "Search" Widget.SearchIcon (shipped [ "Search" ] "IdeSearch")
            , view "scm" "Source control" Widget.BranchIcon (shipped [ "SourceControl" ] "IdeSourceControl")
            , view "git" "Branch" Widget.BranchIcon git
            , view "terminal" "Terminal" Widget.TerminalIcon (Drawn Widget.terminalNew)
            , view "agent" "Agents" Widget.BotIcon (WidgetNamed "IdeAgents")
            , { id = "agents"
              , title = "Review"
              , icon = Widget.CompareIcon
              , mark =
                    if waiting > 0 then
                        Counted waiting

                    else
                        Unmarked
              , shows = WidgetNamed "IdeReview"
              }
            , view "evidence" "Agent's evidence" Widget.BotIcon (System Evidence)
            , view "board" "Agents board" Widget.ChartIcon (Opens AgentsBoard)
            , view "threads" "Chats" Widget.CommentIcon (System Threads)
            , view "problems" "Problems" Widget.FailureIcon (System Problems)
            , view "outline" "Outline" Widget.ListIcon (System Outline)
            , view "debug" "Run and debug" Widget.DebugIcon (shipped [ "Debugger" ] "IdeDebugger")
            , view "tests" "Tests" Widget.TestIcon (Maybe.withDefault testing (Maybe.map WidgetNamed (List.head (List.filter has [ "TestExplorer", "TestRunner" ]))))
            , view "output" "Output" Widget.ListIcon (widgetOr [ "DevServer", "Build", "Requests" ] "No output" "The dev server's or the build's output shows here.")
            , view "timeline" "Timeline" Widget.HistoryIcon (shipped [ "Timeline" ] "IdeTimeline")
            , view "widgets" "Widgets" Widget.DashboardIcon (WidgetNamed "IdeWidgets")
            , view "integrations" "Integrations" Widget.PlugIcon (shipped [ "Integrations" ] "IdeIntegrations")
            , view "gallery" "Widget gallery" Widget.DashboardIcon (Opens Gallery)
            ]

        empty =
            { grid = Nothing, size = 0, shown = Hidden }

        widget pin size =
            { pin = pin, size = size }

        hosted =
            List.filterMap (\names -> Maybe.map (\name -> widget (DocumentPin (Hosted name)) Small) (List.head (List.filter has names)))
                [ [ "QueryLab" ], [ "SentryIssues", "SentryApp" ], [ "PullRequestTriage", "AgentPullRequests", "GitHubWorkspace" ], [ "ActionsRuns" ], [ "Overview" ] ]

        agents =
            List.map (\goal -> widget (AgentPin goal.id) Wide) (List.filter (\goal -> String.isEmpty goal.ended) model.goals)

        home =
            { dock = [ ViewPin "threads", ViewPin "explorer", ViewPin "agents", ViewPin "terminal", DocumentPin Store ]
            , pages = Desktop.paged (agents ++ widget (ViewPin "tests") Small :: widget (ViewPin "git") Small :: hosted)
            }

        commands =
            List.map (\( id, title, run ) -> { id = id, title = title, run = run, when = Always })
                [ ( "home-show", "Go home", Arrange ShowStart )
                , ( "home-switch", "Switch to the previous app", Arrange (SwitchApp 1) )
                , ( "home-palette", "Find anything", Palette "" )
                , ( "home-explorer", "Open the Explorer", Show "explorer" )
                , ( "home-agent", "Open the agents", Show "agent" )
                , ( "home-waiting", "Open what waits for you", Show "agents" )
                , ( "home-terminal", "Open the terminal", Show "terminal" )
                , ( "home-scm", "Open Source control", Show "scm" )
                , ( "home-search", "Open Search", Show "search" )
                , ( "home-problems", "Open Problems", Show "problems" )
                , ( "home-tests", "Open Tests", Show "tests" )
                , ( "home-threads", "Open the Ask threads", Show "threads" )
                , ( "home-board", "Open the agents board", Open AgentsBoard )
                , ( "home-review", "Open the newest change for review", Open NewestReview )
                , ( "home-gallery", "Open the widget gallery", Open Gallery )
                , ( "home-store", "Open the IDE Store", Open Store )
                ]
    in
    { views = views
    , layouts = [ { name = "Home", frame = { rail = [], foot = [], left = empty, right = empty, bottom = empty, center = Home home } } ]
    , status =
        [ { id = "core", side = Trailing, rank = 2, shows = Indicator CoreConnection }
        , { id = "bell", side = Trailing, rank = 3, shows = Indicator NoticeBell }
        ]
            ++ List.map (\text -> { id = "layers", side = Leading, rank = 0, shows = Fact { icon = Just Widget.AttentionIcon, text = text, tip = "The workspace program's layers: which are off, and why", run = Nothing } }) layersFact
            ++ (case model.checkout of
                    OnBranch on ->
                        [ { id = "branch", side = Leading, rank = 1, shows = Fact { icon = Just Widget.BranchIcon, text = on.name, tip = "The branch checked out", run = Nothing } } ]

                    Unread ->
                        []
               )
    , header = [ CommandCentre, ReviewQueue, NoticePanel, People, LayoutMenu ]
    , commands = commands
    , keys =
        [ { chord = { key = "escape", modifiers = [ Desktop.Mod ] }, run = Arrange ShowStart, when = Always }
        , { chord = { key = "tab", modifiers = [ Desktop.Alt ] }, run = Arrange (SwitchApp 1), when = Always }
        , { chord = { key = "tab", modifiers = [ Desktop.Alt, Desktop.Shift ] }, run = Arrange (SwitchApp -1), when = Always }
        ]
    , rules = []
    }
