module DevServer exposing (main)

import Feed exposing (Feed(..))
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Terminal
import Widget


{-| A task the project declares: its name in list_tasks and its shell command.
-}
type Task
    = Task { name : String, command : String }


{-| How a process stands, with its exit code once it ended.
-}
type State
    = Running
    | Exited Int
    | Failed Int


{-| A long-running process of the project.
-}
type Process
    = Process { name : String, command : String, state : State, pid : Int, url : Maybe String, started : String, session : String }


{-| Whose output the log shows: the first process, or the one the person picked.
-}
type Focus
    = First
    | Picked String


{-| How the focused process is shown: the lines it printed, or its own terminal, live, with the keys going to it.
-}
type Sight
    = Lines
    | Console


{-| What the person asked the terminal to do.
-}
type Action
    = Start Task
    | Stop String
    | Restart String


{-| The last action and how it ended.
-}
type Outcome
    = Quiet
    | Asking Action
    | Declined Action String


type Model
    = Model { tasks : Feed (List Task), processes : Feed (List Process), focus : Focus, sight : Sight, logs : Feed (List String), outcome : Outcome }


type Msg
    = GotTasks Decode.Value
    | GotProcesses Decode.Value
    | GotLogs Decode.Value
    | Pick String
    | See Sight
    | Run Action
    | Ran Action (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( Model { tasks = Waiting, processes = Waiting, focus = First, sight = Lines, logs = Waiting, outcome = Quiet }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


focused : Feed (List Process) -> Focus -> Maybe Process
focused processes focus =
    case ( processes, focus ) of
        ( Ready all, First ) ->
            List.head all

        ( Ready all, Picked name ) ->
            case List.filter (\(Process process) -> process.name == name) all of
                picked :: _ ->
                    Just picked

                [] ->
                    List.head all

        _ ->
            Nothing


subscriptions : Model -> Sub Msg
subscriptions (Model model) =
    Sub.batch
        ([ Terminal.listTasksFeed (Encode.object []) GotTasks
         , Terminal.listProcessesFeed (Encode.object []) GotProcesses
         ]
            ++ (focused model.processes model.focus
                    |> Maybe.map
                        (\(Process process) ->
                            [ Terminal.processLogsFeed (Encode.object [ ( "name", Encode.string process.name ), ( "tail", Encode.int 200 ) ]) GotLogs ]
                        )
                    |> Maybe.withDefault []
               )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg (Model model) =
    case msg of
        GotTasks value ->
            ( Model
                { model
                    | tasks =
                        Feed.decode
                            (Decode.field "tasks"
                                (Decode.list
                                    (Decode.map2 (\name command -> Task { name = name, command = command })
                                        (Decode.field "name" Decode.string)
                                        (Decode.field "command" Decode.string)
                                    )
                                )
                            )
                            value
                }
            , Cmd.none
            )

        GotProcesses value ->
            let
                state =
                    Decode.field "state" Decode.string
                        |> Decode.andThen
                            (\tag ->
                                case tag of
                                    "running" ->
                                        Decode.succeed Running

                                    "exited" ->
                                        Decode.map Exited (Decode.field "exitCode" Decode.int)

                                    "failed" ->
                                        Decode.map Failed (Decode.field "exitCode" Decode.int)

                                    _ ->
                                        Decode.fail tag
                            )

                process =
                    Decode.map2 (\made session -> made session)
                        (Decode.map6
                            (\name command now pid url started session -> Process { name = name, command = command, state = now, pid = pid, url = url, started = started, session = session })
                            (Decode.field "name" Decode.string)
                            (Decode.field "command" Decode.string)
                            state
                            (Decode.field "pid" Decode.int)
                            (Decode.maybe (Decode.field "url" Decode.string))
                            (Decode.field "startedAt" Decode.string)
                        )
                        (Decode.field "session" Decode.string)
            in
            ( Model { model | processes = Feed.decode (Decode.field "processes" (Decode.list process)) value }, Cmd.none )

        GotLogs value ->
            ( Model { model | logs = Feed.decode (Decode.field "lines" (Decode.list Decode.string)) value }, Cmd.none )

        Pick name ->
            ( Model { model | focus = Picked name, sight = Lines, logs = Waiting }, Cmd.none )

        See sight ->
            ( Model { model | sight = sight }, Cmd.none )

        Run action ->
            ( Model { model | outcome = Asking action }
            , Live.attempt (Ran action)
                (case action of
                    Start (Task task) ->
                        Terminal.startProcess (Encode.object [ ( "name", Encode.string task.name ), ( "command", Encode.string task.command ) ])

                    Stop name ->
                        Terminal.stopProcess (Encode.object [ ( "name", Encode.string name ) ])

                    Restart name ->
                        Terminal.restartProcess (Encode.object [ ( "name", Encode.string name ) ])
                )
            )

        Ran (Start (Task task)) (Ok _) ->
            ( Model { model | outcome = Quiet, focus = Picked task.name, logs = Waiting }, Cmd.none )

        Ran _ (Ok _) ->
            ( Model { model | outcome = Quiet }, Cmd.none )

        Ran action (Err why) ->
            ( Model { model | outcome = Declined action why }, Cmd.none )


view : Model -> Widget.Widget Msg
view (Model model) =
    let
        described action =
            case action of
                Start (Task task) ->
                    "Start " ++ task.name

                Stop name ->
                    "Stop " ++ name

                Restart name ->
                    "Restart " ++ name

        outcome =
            case model.outcome of
                Quiet ->
                    []

                Asking action ->
                    [ Widget.loading Widget.Active (described action) ]

                Declined action why ->
                    [ Widget.notification Widget.Error (described action) why ]

        running name =
            case model.processes of
                Ready all ->
                    List.head (List.filter (\(Process process) -> process.name == name && process.state == Running) all)

                _ ->
                    Nothing

        broken title feed =
            case feed of
                Refused error ->
                    Widget.notification Widget.Error title (Encode.encode 0 error)

                Garbled report ->
                    Widget.notification Widget.Error title report

                _ ->
                    Widget.skeleton 3

        tasks =
            case model.tasks of
                Ready [] ->
                    Widget.muted "No tasks: the project has no dune-project, package.json scripts or Makefile targets"

                Ready all ->
                    Widget.table [ "Task", "Command", "" ]
                        (List.map
                            (\(Task task) ->
                                [ Widget.text task.name
                                , Widget.code task.command
                                , running task.name
                                    |> Maybe.map (\_ -> Widget.tag Widget.Blue "running")
                                    |> Maybe.withDefault (Widget.button "Start" (Run (Start (Task task))))
                                ]
                            )
                            all
                        )

                other ->
                    broken "Could not list the tasks" other

        badge state =
            case state of
                Running ->
                    Widget.tag Widget.Blue "running"

                Exited code ->
                    Widget.tag Widget.Gray ("exited " ++ String.fromInt code)

                Failed code ->
                    Widget.tag Widget.Red ("failed " ++ String.fromInt code)

        controls (Process process) =
            case process.state of
                Running ->
                    Widget.line [ Widget.tonedButton Widget.Danger "Stop" (Run (Stop process.name)), Widget.tonedButton Widget.Normal "Restart" (Run (Restart process.name)) ]

                Exited _ ->
                    Widget.button "Start again" (Run (Restart process.name))

                Failed _ ->
                    Widget.button "Start again" (Run (Restart process.name))

        processes =
            case model.processes of
                Ready [] ->
                    Widget.muted "Nothing runs: start a task"

                Ready all ->
                    Widget.table [ "Process", "State", "Address", "" ]
                        (List.map
                            (\(Process process) ->
                                [ Widget.column
                                    [ Widget.link process.name (Pick process.name)
                                    , Widget.muted ("pid " ++ String.fromInt process.pid ++ " · since " ++ String.slice 11 19 process.started ++ " UTC")
                                    ]
                                , badge process.state
                                , process.url |> Maybe.map (\url -> Widget.externalLink url url) |> Maybe.withDefault (Widget.muted "—")
                                , controls (Process process)
                                ]
                            )
                            all
                        )

                other ->
                    broken "Could not list the processes" other

        logs =
            case focused model.processes model.focus of
                Nothing ->
                    Widget.none

                Just (Process process) ->
                    case model.sight of
                        Lines ->
                            Widget.column
                                [ Widget.line [ Widget.label ("Output of " ++ process.name), Widget.link "Open its terminal" (See Console) ]
                                , case model.logs of
                                    Ready [] ->
                                        Widget.muted "No output yet"

                                    Ready lines ->
                                        Widget.code (String.join "\n" lines)

                                    other ->
                                        broken "Could not read the output" other
                                ]

                        Console ->
                            Widget.column
                                [ Widget.line [ Widget.label ("Terminal of " ++ process.name), Widget.link "Show the lines" (See Lines) ]
                                , Widget.terminal { session = process.session }
                                ]
    in
    Widget.panel "Dev server" (outcome ++ [ Widget.label "Tasks", tasks, Widget.label "Processes", processes, logs ])
