module Preview exposing (main)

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


{-| A running process: serving at the address it printed, or still booting.
-}
type Server
    = Serving { name : String, url : String }
    | Booting String


{-| Which server the preview shows: the first one, or the one the person picked.
-}
type Focus
    = First
    | Picked String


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
    = Model { tasks : Feed (List Task), servers : Feed (List Server), focus : Focus, outcome : Outcome }


type Msg
    = GotTasks Decode.Value
    | GotProcesses Decode.Value
    | Pick String
    | Run Action
    | Ran Action (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( Model { tasks = Waiting, servers = Waiting, focus = First, outcome = Quiet }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.batch [ Terminal.listTasksFeed (Encode.object []) GotTasks, Terminal.listProcessesFeed (Encode.object []) GotProcesses ]
        }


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
                server =
                    Decode.map3
                        (\name state url ->
                            case ( state, url ) of
                                ( "running", Just address ) ->
                                    Just (Serving { name = name, url = address })

                                ( "running", Nothing ) ->
                                    Just (Booting name)

                                _ ->
                                    Nothing
                        )
                        (Decode.field "name" Decode.string)
                        (Decode.field "state" Decode.string)
                        (Decode.maybe (Decode.field "url" Decode.string))
            in
            ( Model { model | servers = Feed.decode (Decode.field "processes" (Decode.map (List.filterMap identity) (Decode.list server))) value }, Cmd.none )

        Pick name ->
            ( Model { model | focus = Picked name }, Cmd.none )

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

        Ran _ (Ok _) ->
            ( Model { model | outcome = Quiet }, Cmd.none )

        Ran action (Err why) ->
            ( Model { model | outcome = Declined action why }, Cmd.none )


view : Model -> Widget.Widget Msg
view (Model model) =
    let
        serving =
            case model.servers of
                Ready all ->
                    List.filterMap
                        (\server ->
                            case server of
                                Serving found ->
                                    Just found

                                Booting _ ->
                                    Nothing
                        )
                        all

                _ ->
                    []

        booting =
            case model.servers of
                Ready all ->
                    List.filterMap
                        (\server ->
                            case server of
                                Booting name ->
                                    Just name

                                Serving _ ->
                                    Nothing
                        )
                        all

                _ ->
                    []

        shown =
            case model.focus of
                First ->
                    List.head serving

                Picked name ->
                    case List.filter (\found -> found.name == name) serving of
                        picked :: _ ->
                            Just picked

                        [] ->
                            List.head serving

        devTask =
            case model.tasks of
                Ready tasks ->
                    List.head (List.filterMap (\suffix -> List.head (List.filter (\(Task task) -> String.endsWith suffix task.name) tasks)) [ ": dev", ": start", ": serve", ": preview" ])

                _ ->
                    Nothing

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

        picker =
            case ( serving, shown ) of
                ( _ :: _ :: _, Just current ) ->
                    [ Widget.select "Server" (List.map (\found -> found.name) serving) current.name Pick ]

                _ ->
                    []

        body =
            case ( model.servers, shown, booting ) of
                ( Ready _, Just found, _ ) ->
                    Widget.preview { url = found.url, title = found.name }

                ( Ready _, Nothing, name :: _ ) ->
                    Widget.loading Widget.Active ("Waiting for " ++ name ++ " to print its address")

                ( Ready _, Nothing, [] ) ->
                    case devTask of
                        Just (Task task) ->
                            Widget.emptyState Widget.NoData
                                "Start the dev server"
                                ("Nothing runs yet. Start " ++ task.name ++ " (" ++ task.command ++ ") to preview the app here.")
                                [ Widget.button ("Start " ++ task.name) (Run (Start (Task task))) ]

                        Nothing ->
                            Widget.emptyState Widget.NoData
                                "Start the dev server"
                                "Nothing runs yet, and the project declares no dev, start, serve or preview task. Start a process from the Dev server widget."
                                []

                ( Refused error, _, _ ) ->
                    Widget.notification Widget.Error "Could not list the processes" (Encode.encode 0 error)

                ( Garbled report, _, _ ) ->
                    Widget.notification Widget.Error "Could not list the processes" report

                ( Waiting, _, _ ) ->
                    Widget.skeleton 6
    in
    Widget.screen "Preview"
        (Widget.page
            { title = "Preview"
            , subtitle = shown |> Maybe.map (\found -> found.name ++ " · " ++ found.url) |> Maybe.withDefault "The running dev server, inside the IDE"
            , actions =
                shown
                    |> Maybe.map (\found -> [ Widget.tonedButton Widget.Normal "Restart" (Run (Restart found.name)), Widget.tonedButton Widget.Danger "Stop" (Run (Stop found.name)) ])
                    |> Maybe.withDefault []
            , body = Widget.column (outcome ++ picker ++ [ body ])
            }
        )
