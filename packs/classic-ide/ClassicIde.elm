module ClassicIde exposing (Model, Msg, Seat(..), main, seat, starter)

{-| The Classic IDE workspace pack: the IDE of docs/research/visual.md as a desktop, and the starter of the workspace program (docs/os.md §2): the layers of the organization, teams, the role, the project and the person apply over `starter`, and `main` is the starter alone (safe mode, and the fallback when no stack builds). It declares what can be placed (views), named layouts that place them (in a project the two agent-first modes first: Agents, the default, a canvas of the agents' conversation that is the start prompt alone until the first goal, and Diff, a canvas of the change waiting for review; the code panel and the bottom panel come in by key or button; then the three start surfaces, Chat only, Projects and Setup, and Code, Review, Screens; with no project open only the start surfaces), the status bar, the header, the palette's commands and the key bindings; the shell draws them and keeps the person's arrangement (sizes, shown docks, open documents) on top. The views' content lives in the pack's widgets (IdeExplorer, IdeAgents, IdeReview, IdeWidgets, IdeWork), in whichever project widgets exist (Search, SourceControl, Problems, TestExplorer…), found through Bus.widgets, and in the shell's own places: the agents board, the gallery of widget cards and the projects open as documents, the Ask threads sit in the bottom panel.
-}

import Action exposing (Action(..), Ref(..))
import Bus
import Desktop exposing (Center(..), Grid(..), HeaderItem(..), Indicator(..), Mark(..), Modifier(..), Shown(..), Shows(..), Side(..), StatusShows(..), System(..), When(..))
import Git
import Json.Decode as Decode
import Json.Encode as Encode
import Layer
import Live
import Node
import Widget


type alias Model =
    { widgets : List Bus.Hosted
    , budget : Bus.Budget
    , decisions : List Bus.Decision
    , staged : List Bus.Staged
    , pulls : List Bus.Pull
    , branch : Branch
    , project : Named
    , core : Layer.Core
    , here : Here
    , window : Window
    , begun : Begun
    , branches : List String
    , labels : List Bus.Branch
    , switching : Switching
    , people : List Bus.Present
    }


{-| How the session screen sits (docs/design/DESIGN.md §13, The session): the Stage while one person works with the agents, the Room once a second person is present or a change reaches review.
-}
type Seat
    = Stage
    | Room


seat : List Bus.Present -> List Bus.Decision -> Seat
seat people decisions =
    let
        company =
            case List.foldl (\person seen -> if List.member person.person seen then seen else person.person :: seen) [] people of
                _ :: _ :: _ ->
                    Together

                _ ->
                    Alone

        review =
            case List.filter (\decision -> decision.waiting == Bus.Review) decisions of
                [] ->
                    NothingWaits

                _ :: _ ->
                    ChangeWaits
    in
    case ( company, review ) of
        ( Alone, NothingWaits ) ->
            Stage

        _ ->
            Room


{-| Who is in the session: one person, or more.
-}
type Company
    = Alone
    | Together


{-| Whether a change waits for its review.
-}
type Review
    = NothingWaits
    | ChangeWaits


{-| How the last switch of branch from the header went: none asked, or refused with git's reason.
-}
type Switching
    = Switched
    | Refused String String


{-| Whether the project has had a goal yet: until then the Agents canvas is the start prompt alone.
-}
type Begun
    = NoGoalYet
    | GoalsGiven


{-| Whether this window has a project open: until node.here says, it is taken to have one.
-}
type Window
    = WithProject
    | WithoutProject


{-| The project's name: its first remote's repository, else its folder, until either is read.
-}
type Named
    = Unnamed
    | FromFolder String
    | FromRemote String


{-| What the project's checkout is, and the model its agents use, as node.here reads them.
-}
type Here
    = HereUnread
    | HereRead { repository : Repository, model : Chosen }


type Repository
    = NoRepository
    | NoCommit String
    | Committed


{-| The model in a word for the status bar, and whether agents can start with it.
-}
type Chosen
    = NoModel
    | ModelReady String
    | KeyMissing String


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
    | GotHere Decode.Value
    | GotGoals (List Bus.Goal)
    | GotBranches Decode.Value
    | GotLabels (List Bus.Branch)
    | Checkout String
    | CheckedOut String (Result String Decode.Value)
    | GotPeople (List Bus.Present)


main : Live.Program Model Msg (Desktop.Desktop Msg)
main =
    Layer.program starter []


starter : Layer.Base Model Msg
starter =
    { init = ( { widgets = [], budget = { tokens = 0, running = 0, waiting = 0 }, decisions = [], staged = [], pulls = [], branch = Unread, project = Unnamed, core = Layer.unknown, here = HereUnread, window = WithProject, begun = NoGoalYet, branches = [], labels = [], switching = Switched, people = [] }, Cmd.none )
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
                , Node.hereFeed (Encode.object []) GotHere
                , Bus.on Bus.goals GotGoals
                , Git.gitBranchesFeed (Encode.object []) GotBranches
                , Bus.on Bus.branches GotLabels
                , Bus.on Bus.people GotPeople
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

        GotBranches value ->
            ( { model | branches = Result.withDefault model.branches (Decode.decodeValue (Decode.field "branches" (Decode.list Decode.string)) value) }, Cmd.none )

        GotLabels labels ->
            ( { model | labels = labels }, Cmd.none )

        GotPeople people ->
            ( { model | people = people }, Cmd.none )

        Checkout name ->
            ( model, Live.attempt (CheckedOut name) (Git.gitCheckout (Encode.object [ ( "branch", Encode.string name ) ])) )

        CheckedOut name outcome ->
            ( { model
                | switching =
                    case outcome of
                        Ok _ ->
                            Switched

                        Err reason ->
                            Refused name reason
              }
            , Cmd.none
            )

        GotGoals goals ->
            ( { model
                | begun =
                    case goals of
                        [] ->
                            NoGoalYet

                        _ ->
                            GoalsGiven
              }
            , Cmd.none
            )

        GotHere value ->
            let
                repository =
                    Decode.oneOf
                        [ Decode.field "repository" (Decode.field "unborn" (Decode.map NoCommit Decode.string))
                        , Decode.field "repository" (Decode.field "on" (Decode.succeed Committed))
                        , Decode.field "repository" (Decode.field "detached" (Decode.succeed Committed))
                        , Decode.succeed NoRepository
                        ]

                named =
                    Decode.oneOf
                        [ Decode.field "model" (Decode.field "model" Decode.string)
                        , Decode.field "model" (Decode.field "command" Decode.string)
                        , Decode.field "model" (Decode.field "provider" (Decode.map (\_ -> "Replay") Decode.string))
                        ]

                setup =
                    Decode.field "model" (Decode.field "state" Decode.string)
                        |> Decode.andThen
                            (\state ->
                                case state of
                                    "set" ->
                                        Decode.map2
                                            (\name key ->
                                                if key == "missing" then
                                                    KeyMissing name

                                                else
                                                    ModelReady name
                                            )
                                            named
                                            (Decode.oneOf [ Decode.at [ "model", "key" ] Decode.string, Decode.succeed "" ])

                                    _ ->
                                        Decode.succeed NoModel
                            )
            in
            ( { model
                | here = Result.withDefault model.here (Decode.decodeValue (Decode.map2 (\found chosen -> HereRead { repository = found, model = chosen }) repository setup) value)
                , window =
                    case Decode.decodeValue (Decode.field "kind" Decode.string) value of
                        Ok "launcher" ->
                            WithoutProject

                        _ ->
                            WithProject
                , project =
                    case ( model.project, Decode.decodeValue (Decode.field "name" Decode.string) value ) of
                        ( FromRemote name, _ ) ->
                            FromRemote name

                        ( _, Ok name ) ->
                            FromFolder name

                        ( kept, Err _ ) ->
                            kept
              }
            , Cmd.none
            )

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
            ( { model | project = Result.withDefault model.project (Result.map (\url -> FromRemote (named url)) (Decode.decodeValue first value)) }, Cmd.none )


desktop : Layer.Context -> Model -> Desktop.Desktop Msg
desktop context model =
    let
        has name =
            List.any (\hosted -> hosted.name == name) model.widgets

        firstOf names =
            List.head (List.filter has names)

        widgetOr names hint =
            Maybe.withDefault (Drawn (Widget.column [ Widget.label hint.title, Widget.muted hint.text ])) (Maybe.map WidgetNamed (firstOf names))

        shipped names own =
            WidgetNamed (Maybe.withDefault own (firstOf names))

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
            , view "search" "Search" Widget.SearchIcon (shipped [ "Search" ] "IdeSearch")
            , view "scm" "Source control" Widget.BranchIcon (shipped [ "SourceControl" ] "IdeSourceControl")
            , view "branches" "Branches" Widget.BranchIcon (WidgetNamed "IdeBranches")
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
            , view "debug" "Run and debug" Widget.DebugIcon (shipped [ "Debugger" ] "IdeDebugger")
            , view "tests" "Tests" Widget.TestIcon (widgetOr [ "TestExplorer", "TestRunner" ] (hinted "Tests" "Running tests comes from a test widget this project does not have yet: ask the agents to write one for its test runner."))
            , view "widgets" "Widgets" Widget.DashboardIcon (WidgetNamed "IdeWidgets")
            , view "integrations" "Integrations" Widget.PlugIcon (shipped [ "Integrations" ] "IdeIntegrations")
            , view "settings" "Settings" Widget.SettingsIcon (Drawn settings)
            , view "problems" "Problems" Widget.FailureIcon (System Problems)
            , view "project-problems" "Project problems" Widget.FailureIcon (shipped [ "Problems", "Build" ] "IdeProblems")
            , view "outline" "Outline" Widget.ListIcon (System Outline)
            , view "terminal" "Terminal" Widget.TerminalIcon (Drawn Widget.terminalNew)
            , view "terminals" "Terminals" Widget.TerminalIcon (shipped [ "Terminals" ] "IdeTerminals")
            , view "test-runs" "Tests" Widget.TestIcon (widgetOr [ "TestRunner", "TestExplorer" ] (hinted "No tests run yet" "The latest run shows here once the project has a test widget for its runner."))
            , view "output" "Output" Widget.ListIcon (widgetOr [ "DevServer", "Build", "Requests" ] (hinted "No output" "The dev server's or the build's output shows here."))
            , view "timeline" "Timeline" Widget.HistoryIcon (shipped [ "Timeline" ] "IdeTimeline")
            , view "work" "Agents' work" Widget.ChartIcon (WidgetNamed "IdeWork")
            , view "agent" "Agents" Widget.BotIcon (WidgetNamed "IdeAgents")
            , view "evidence" "Agent" Widget.BotIcon (System Evidence)
            , view "board" "Agents board" Widget.ChartIcon (Opens AgentsBoard)
            , view "threads" "Threads" Widget.HistoryIcon (System Threads)
            , view "workspace" "Workspace" Widget.SettingsIcon (Drawn layersView)
            , view "start" "Start" Widget.CommentIcon (WidgetNamed "IdeStart")
            , view "projects" "Projects" Widget.FolderIcon (WidgetNamed "IdeProjects")
            , view "setup" "Setup" Widget.CheckIcon (WidgetNamed "IdeSetup")
            , view "diff" "Diff" Widget.CompareIcon (System Diff)
            , view "room" "Review room" Widget.CompareIcon (WidgetNamed "IdeRoom")
            ]
                ++ List.map (\hosted -> view ("widget:" ++ hosted.name) hosted.name Widget.DashboardIcon (WidgetNamed hosted.name)) model.widgets

        starting =
            [ "start", "projects", "setup", "integrations" ]

        startLayouts docks =
            List.map (\( name, welcome ) -> { name = name, frame = { rail = [], foot = [], left = docks.left, right = docks.right, bottom = docks.bottom, center = Welcome welcome } })
                [ ( "Chat only", "start" ), ( "Projects", "projects" ), ( "Setup", "setup" ) ]

        startCommands =
            [ ( "start-chat", "Start: Chat only", Switch "Chat only" )
            , ( "start-projects", "Start: Projects", Switch "Projects" )
            , ( "start-setup", "Start: Setup", Switch "Setup" )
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
            { grid = Just (Stack [ "problems", "project-problems" ] "terminal" [ "test-runs", "output", "timeline", "work", "threads", "workspace" ]), size = 216, shown = Shown }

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

        seated =
            seat model.people model.decisions
    in
    case model.window of
        WithoutProject ->
            { views = List.filter (\each -> List.member each.id starting) views
            , layouts = startLayouts { left = { grid = Nothing, size = 272, shown = Hidden }, right = { grid = Nothing, size = 400, shown = Hidden }, bottom = { grid = Nothing, size = 216, shown = Hidden } }
            , status = []
            , commands = List.map (\( id, title, run ) -> { id = id, title = title, run = run, when = Always }) startCommands
            , keys = []
            , rules = []
            , header = [ LayoutMenu, NoticePanel ]
            }

        WithProject ->
            { views = views
            , layouts =
                [ { name = "Agents"
                  , frame =
                        { rail = []
                        , foot = []
                        , left = { grid = Just (Stack [] "explorer" [ "search", "scm", "branches", "outline" ]), size = 240, shown = Shown }
                        , right =
                            Desktop.hidden
                                (Desktop.dock 320
                                    (case seated of
                                        Stage ->
                                            [ "evidence", "threads", "room" ]

                                        Room ->
                                            [ "evidence", "threads", "agent" ]
                                    )
                                )
                        , bottom = Desktop.hidden bottom
                        , center =
                            Canvas
                                (case ( model.begun, seated ) of
                                    ( NoGoalYet, _ ) ->
                                        "start"

                                    ( GoalsGiven, Stage ) ->
                                        "agent"

                                    ( GoalsGiven, Room ) ->
                                        "room"
                                )
                        }
                  }
                , { name = "Diff"
                  , frame =
                        { rail = []
                        , foot = []
                        , left = { grid = Just (Stack [] "explorer" [ "search", "scm", "branches", "outline" ]), size = 240, shown = Shown }
                        , right = Desktop.dock 288 [ "evidence", "agent" ]
                        , bottom = Desktop.hidden bottom
                        , center = Canvas "diff"
                        }
                  }
                ]
                    ++ startLayouts { left = Desktop.hidden (outlined "explorer"), right = Desktop.hidden (Desktop.dock 400 [ "agent", "evidence" ]), bottom = Desktop.hidden bottom }
                    ++ [ { name = "Code"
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
                List.concat
                    [ [ case model.here of
                            HereRead { repository } ->
                                case repository of
                                    NoRepository ->
                                        fact "branch" Leading 0 (Just Widget.BranchIcon) "No repository" "This folder is not a git repository yet; the agent pane makes it one" (Just (Show "agent"))

                                    NoCommit name ->
                                        fact "branch" Leading 0 (Just Widget.BranchIcon) (name ++ ", no commit") "The repository has no commit yet; the agent pane makes the first" (Just (Show "agent"))

                                    Committed ->
                                        fact "branch" Leading 0 (Just Widget.BranchIcon) branchName "The branch of the project's checkout" (Just (Show "scm"))

                            HereUnread ->
                                fact "branch" Leading 0 (Just Widget.BranchIcon) branchName "The branch of the project's checkout" (Just (Show "scm"))
                      ]
                    , case model.branch of
                        OnBranch on ->
                            if on.ahead + on.behind > 0 then
                                [ fact "sync" Leading 1 (Just Widget.SyncIcon) ("↓" ++ String.fromInt on.behind ++ " ↑" ++ String.fromInt on.ahead) "Commits behind and ahead of the upstream" (Just (Show "scm")) ]

                            else
                                []

                        Unread ->
                            []
                    , [ { id = "problems", side = Leading, rank = 2, shows = Indicator OpenProblems }
                      , if model.budget.running > 0 then
                            fact "running" Leading 3 (Just Widget.RunningIcon) (String.fromInt model.budget.running ++ " running") "Agents at work" (Just (Show "agent"))

                        else
                            fact "running" Leading 3 (Just Widget.BotIcon) "Agents" "The agent pane: give the agents a goal" (Just (Show "agent"))
                      ]
                    , if waiting > 0 then
                        [ fact "waiting"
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
                        ]

                      else
                        []
                    , [ { id = "cursor", side = Trailing, rank = 0, shows = Indicator CursorPosition }
                      , { id = "encoding", side = Trailing, rank = 1, shows = Indicator FileEncoding }
                      , { id = "language", side = Trailing, rank = 2, shows = Indicator FileLanguage }
                      ]
                    , if built > 0 then
                        [ fact "widgets" Trailing 3 (Just Widget.DashboardIcon) (String.fromInt built ++ " widgets live") "Widgets that build and draw" (Just (Show "widgets")) ]

                      else
                        []
                    , case model.here of
                        HereRead here ->
                            case here.model of
                                NoModel ->
                                    [ fact "model" Trailing 4 (Just Widget.ModelIcon) "No model" "Agents need a model before they start: Set up a model" (Just (Palette ">Set up a model")) ]

                                KeyMissing name ->
                                    [ fact "model" Trailing 4 (Just Widget.ModelIcon) (name ++ " · no key") "The model's key variable is not set: Set up a model" (Just (Palette ">Set up a model")) ]

                                ModelReady name ->
                                    [ fact "model" Trailing 4 (Just Widget.ModelIcon) name "The model the project's agents use, from .teaide/model.json" Nothing ]

                        HereUnread ->
                            []
                    , if model.budget.tokens > 0 then
                        [ fact "tokens" Trailing 5 (Just Widget.MeterIcon) (compact model.budget.tokens ++ " tokens") (String.fromInt model.budget.tokens ++ " tokens the agents spent") Nothing ]

                      else
                        []
                    , [ { id = "core", side = Trailing, rank = 6, shows = Indicator CoreConnection }
                      , { id = "bell", side = Trailing, rank = 7, shows = Indicator NoticeBell }
                      ]
                    , Maybe.withDefault [] (Maybe.map (\text -> [ fact "layers" Leading 5 (Just Widget.AttentionIcon) text "The workspace program's layers: which are off, and why" (Just (Show "workspace")) ]) layersFact)
                    ]
            , commands =
                List.map (\( id, title, run ) -> { id = id, title = title, run = run, when = Always })
                    (startCommands
                        ++ [ ( "mode-agents", "Switch to Agents", Switch "Agents" )
                           , ( "mode-diff", "Switch to Diff", Switch "Diff" )
                           , ( "toggle-code", "Show or hide the code panel", Toggle "code" )
                           , ( "layout-code", "Switch to the Code layout", Switch "Code" )
                    , ( "layout-review", "Switch to the Review layout", Switch "Review" )
                    , ( "layout-screens", "Switch to the Screens layout", Switch "Screens" )
                    , ( "show-explorer", "Show the Explorer", Show "explorer" )
                    , ( "show-search", "Show Search", Show "search" )
                    , ( "show-scm", "Show Source control", Show "scm" )
                    , ( "show-branches", "Show branches", Show "branches" )
                    , ( "show-terminals", "Show Terminals", Show "terminals" )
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
                    , ( "show-room", "Show the review room", Show "room" )
                    , ( "show-workspace", "Show the workspace layers", Show "workspace" )
                    , ( "toggle-side-bar", "Toggle the side bar", Toggle "left" )
                    , ( "toggle-panel", "Toggle the bottom panel", Toggle "bottom" )
                    , ( "toggle-agent-pane", "Toggle the agent pane", Toggle "right" )
                    , ( "toggle-terminal", "Toggle the terminal", Toggle "terminal" )
                    , ( "open-board", "Open the agents board", Open AgentsBoard )
                    , ( "open-gallery", "Open the widget gallery", Open Gallery )
                    , ( "find-command", "Run a command", Palette ">" )
                    ]
                    )
            , keys =
                List.map (\( modifiers, key, run ) -> { chord = { key = key, modifiers = modifiers }, run = run, when = AnyOf [ InLayout "Agents", InLayout "Diff" ] })
                    [ ( [ Mod ], "1", Switch "Agents" )
                    , ( [ Mod ], "2", Switch "Diff" )
                    ]
                    ++ List.map (\( modifiers, key, run ) -> { chord = { key = key, modifiers = modifiers }, run = run, when = Always })
                    [ ( [ Mod ], "e", Toggle "code" )
                    , ( [ Mod ], "b", Toggle "left" )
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
                    , text =
                        case model.project of
                            FromRemote name ->
                                name

                            FromFolder name ->
                                name

                            Unnamed ->
                                "Project"
                    , items = [ ( "Show the Explorer", Show "explorer" ), ( "Find a file", Palette "" ), ( "Find in files", Show "search" ), ( "Projects and hosts", Open Projects ) ]
                    }
                , Sections
                    { id = "branch"
                    , icon = Widget.BranchIcon
                    , text =
                        case ( model.here, String.isEmpty branchName ) of
                            ( HereRead { repository }, _ ) ->
                                case repository of
                                    NoRepository ->
                                        "No repository"

                                    NoCommit name ->
                                        name

                                    Committed ->
                                        branchName

                            ( HereUnread, True ) ->
                                "No branch"

                            ( HereUnread, False ) ->
                                branchName
                    , sections =
                        let
                            short text =
                                if String.length text > 48 then
                                    String.trimRight (String.left 47 text) ++ "…"

                                else
                                    text

                            goals =
                                List.filter (\label -> String.isEmpty label.agent && List.member label.branch model.branches) model.labels

                            unknown =
                                List.filter (\name -> String.startsWith "teaide/" name && not (List.any (\label -> label.branch == name) model.labels)) model.branches
                        in
                        (case model.switching of
                            Refused name reason ->
                                [ { heading = "Could not switch to " ++ name ++ ": " ++ reason, items = [] } ]

                            Switched ->
                                []
                        )
                            ++ [ { heading = "Your branches"
                                 , items =
                                    List.map
                                        (\name ->
                                            if name == branchName then
                                                ( name ++ " · current", Show "branches" )

                                            else
                                                ( name, Tell (Checkout name) )
                                        )
                                        (List.filter (\name -> not (String.startsWith "teaide/" name)) model.branches)
                                 }
                               ]
                            ++ (case ( goals, unknown ) of
                                    ( [], [] ) ->
                                        []

                                    _ ->
                                        [ { heading = "Agents' branches"
                                          , items = List.map (\label -> ( short label.title, Show "branches" )) goals ++ List.map (\name -> ( name, Show "branches" )) unknown
                                          }
                                        ]
                               )
                            ++ [ { heading = "", items = [ ( "Show branches", Show "branches" ), ( "Source control", Show "scm" ) ] } ]
                    }
                , Modes [ "Agents", "Diff" ]
                , CommandCentre
                , Summon { dock = "code", icon = Widget.CodeIcon, text = "Code" }
                , Summon { dock = "bottom", icon = Widget.BottomPanelIcon, text = "Panel" }
                , LayoutMenu
                , ReviewQueue
                , NoticePanel
                , People
                ]
            }
