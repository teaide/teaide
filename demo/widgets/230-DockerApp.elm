module DockerApp exposing (main)

import Bus
import Docker
import Feed
import Json.Decode
import Json.Encode
import Live
import Widget


{-| Whether a container runs; one that ended keeps its exit code.
-}
type Power
    = Up
    | Exited Int
    | Other String


type alias Container =
    { id : String
    , name : String
    , image : String
    , power : Power
    , ports : List String
    , created : String
    , started : String
    , finished : String
    , restarts : Int
    , networks : List String
    }


type alias Image =
    { id : String, tags : List String, created : String, size : Int }


{-| Where the person is: the lists, or one container.
-}
type Place
    = Lists
    | AtContainer String


{-| A change the person asks Docker for; a restart is a stop and then a start.
-}
type Action
    = Start
    | Stop
    | Restart
    | Remove


type Step
    = Idle
    | Confirming Container
    | Running Action Container
    | Done Action Container
    | Denied Action Container String


type alias Model =
    { containers : Feed.Feed (List Container)
    , images : Feed.Feed (List Image)
    , place : Place
    , logs : Feed.Feed (List String)
    , step : Step
    }


type Msg
    = GotContainers Json.Decode.Value
    | GotImages Json.Decode.Value
    | GotLogs Json.Decode.Value
    | Go Place
    | Do Action Container
    | Ask Container
    | Dismiss
    | Stopped Container (Result String Json.Decode.Value)
    | Ran Action Container (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { containers = Feed.Waiting, images = Feed.Waiting, place = Lists, logs = Feed.Waiting, step = Idle }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


listed : Json.Decode.Decoder a -> Json.Decode.Decoder (List a)
listed decoder =
    Json.Decode.oneOf [ Json.Decode.field "result" (Json.Decode.list decoder), Json.Decode.list decoder ]


subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        ([ Docker.listContainersFeed (Json.Encode.object [ ( "all", Json.Encode.bool True ) ]) GotContainers
         , Docker.listImagesFeed (Json.Encode.object []) GotImages
         ]
            ++ (case model.place of
                    AtContainer id ->
                        [ Docker.fetchContainerLogsFeed (Json.Encode.object [ ( "container_id", Json.Encode.string id ), ( "tail", Json.Encode.int 100 ) ]) GotLogs ]

                    Lists ->
                        []
               )
        )


call : Action -> Container -> Cmd Msg
call action container =
    let
        target =
            Json.Encode.object [ ( "container_id", Json.Encode.string container.id ) ]
    in
    case action of
        Start ->
            Live.attempt (Ran Start container) (Docker.startContainer target)

        Stop ->
            Live.attempt (Ran Stop container) (Docker.stopContainer target)

        Restart ->
            Live.attempt (Stopped container) (Docker.stopContainer target)

        Remove ->
            Live.attempt (Ran Remove container) (Docker.removeContainer (Json.Encode.object [ ( "container_id", Json.Encode.string container.id ), ( "force", Json.Encode.bool True ) ]))


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotContainers value ->
            let
                text path =
                    Json.Decode.oneOf [ Json.Decode.at path Json.Decode.string, Json.Decode.succeed "" ]

                bound inner parts =
                    case parts of
                        "HostPort" :: _ :: host :: rest ->
                            (host ++ "->" ++ inner) :: bound inner rest

                        part :: rest ->
                            if String.endsWith "/tcp" part || String.endsWith "/udp" part then
                                bound part rest

                            else
                                bound inner rest

                        [] ->
                            []

                bindings =
                    Json.Decode.value |> Json.Decode.map (\ports -> bound "" (String.split "\"" (Json.Encode.encode 0 ports)))

                container =
                    Json.Decode.map5
                        (\id name image ( power, ports ) rest ->
                            { id = id
                            , name = name
                            , image = image
                            , power = power
                            , ports = ports
                            , created = rest.created
                            , started = rest.started
                            , finished = rest.finished
                            , restarts = rest.restarts
                            , networks = rest.networks
                            }
                        )
                        (Json.Decode.oneOf [ Json.Decode.field "short_id" Json.Decode.string, Json.Decode.field "id" Json.Decode.string ])
                        (Json.Decode.field "name" Json.Decode.string)
                        (Json.Decode.oneOf [ Json.Decode.at [ "config", "image" ] Json.Decode.string, Json.Decode.at [ "image", "tags" ] (Json.Decode.index 0 Json.Decode.string), Json.Decode.succeed "" ])
                        (Json.Decode.map3
                            (\status code ports ->
                                ( case status of
                                    "running" ->
                                        Up

                                    "exited" ->
                                        Exited code

                                    other ->
                                        Other other
                                , ports
                                )
                            )
                            (Json.Decode.field "status" Json.Decode.string)
                            (Json.Decode.oneOf [ Json.Decode.at [ "state", "ExitCode" ] Json.Decode.int, Json.Decode.succeed 0 ])
                            (Json.Decode.oneOf [ Json.Decode.field "ports" bindings, Json.Decode.succeed [] ])
                        )
                        (Json.Decode.map5 (\created started finished restarts networks -> { created = created, started = started, finished = finished, restarts = restarts, networks = networks })
                            (text [ "created" ])
                            (text [ "state", "StartedAt" ])
                            (text [ "state", "FinishedAt" ])
                            (Json.Decode.oneOf [ Json.Decode.field "restart_count" Json.Decode.int, Json.Decode.succeed 0 ])
                            (Json.Decode.oneOf [ Json.Decode.field "networks" (Json.Decode.list Json.Decode.string), Json.Decode.succeed [] ])
                        )
            in
            ( { model | containers = Feed.decode (listed container) value }, Cmd.none )

        GotImages value ->
            ( { model
                | images =
                    Feed.decode
                        (listed
                            (Json.Decode.map4 Image
                                (Json.Decode.oneOf [ Json.Decode.field "short_id" Json.Decode.string, Json.Decode.field "id" Json.Decode.string ])
                                (Json.Decode.oneOf [ Json.Decode.field "tags" (Json.Decode.list Json.Decode.string), Json.Decode.succeed [] ])
                                (Json.Decode.oneOf [ Json.Decode.field "created" Json.Decode.string, Json.Decode.succeed "" ])
                                (Json.Decode.oneOf [ Json.Decode.field "size" Json.Decode.int, Json.Decode.succeed 0 ])
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotLogs value ->
            ( { model | logs = Feed.decode (Json.Decode.field "logs" (Json.Decode.list Json.Decode.string)) value }, Cmd.none )

        Go place ->
            ( { model | place = place, logs = Feed.Waiting }, Cmd.none )

        Ask container ->
            ( { model | step = Confirming container }, Cmd.none )

        Dismiss ->
            ( { model | step = Idle }, Cmd.none )

        Do action container ->
            ( { model | step = Running action container }, call action container )

        Stopped container (Ok _) ->
            ( model, Live.attempt (Ran Restart container) (Docker.startContainer (Json.Encode.object [ ( "container_id", Json.Encode.string container.id ) ])) )

        Stopped container (Err why) ->
            ( { model | step = Denied Restart container why }, Cmd.none )

        Ran Remove container (Ok _) ->
            ( { model | step = Done Remove container, place = Lists }, Cmd.none )

        Ran action container (Ok _) ->
            ( { model | step = Done action container }, Cmd.none )

        Ran action container (Err why) ->
            ( { model | step = Denied action container why }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        containers =
            Feed.withDefault [] model.containers

        verb action =
            case action of
                Start ->
                    "Start"

                Stop ->
                    "Stop"

                Restart ->
                    "Restart"

                Remove ->
                    "Remove"

        outcome =
            case model.step of
                Running action container ->
                    [ Widget.loading Widget.Active (verb action ++ " " ++ container.name ++ ": waiting for confirmation") ]

                Done action container ->
                    [ Widget.notification Widget.Success (verb action ++ " " ++ container.name) "Docker did it" ]

                Denied action container why ->
                    [ Widget.notification Widget.Error (verb action ++ " " ++ container.name ++ " was refused") why ]

                _ ->
                    []

        dialog =
            case model.step of
                Confirming container ->
                    [ Widget.dangerDialog
                        { title = "Remove container"
                        , open = Widget.On
                        , body = Widget.text (container.name ++ " is stopped if it runs and removed with its writable layer.")
                        , confirm = "Remove"
                        , onConfirm = Do Remove container
                        , onClose = Dismiss
                        }
                    ]

                _ ->
                    []

        powerTag power =
            case power of
                Up ->
                    Widget.status Bus.Done "running"

                Exited 0 ->
                    Widget.status Bus.Stopped "exited (0)"

                Exited code ->
                    Widget.status Bus.Failed ("exited (" ++ String.fromInt code ++ ")")

                Other status ->
                    Widget.status Bus.Queued status

        offers container =
            case container.power of
                Up ->
                    [ ( "Stop", Do Stop container ), ( "Restart", Do Restart container ), ( "Remove", Ask container ) ]

                _ ->
                    [ ( "Start", Do Start container ), ( "Remove", Ask container ) ]

        megabytes size =
            String.fromInt (size // 1000000) ++ " MB"

        brief stamp =
            String.left 16 (String.replace "T" " " stamp)

        lists =
            { title = "Docker"
            , subtitle = String.fromInt (List.length (List.filter (\container -> container.power == Up) containers)) ++ " of " ++ String.fromInt (List.length containers) ++ " containers running"
            , actions = []
            , body =
                Widget.column
                    (outcome
                        ++ [ Widget.tabs
                                [ ( "Containers"
                                  , case model.containers of
                                        Feed.Waiting ->
                                            Widget.skeleton 5

                                        Feed.Ready found ->
                                            Widget.table [ "Name", "Image", "Status", "Ports", "Started", "" ]
                                                (List.map
                                                    (\container ->
                                                        [ Widget.link container.name (Go (AtContainer container.id))
                                                        , Widget.code container.image
                                                        , powerTag container.power
                                                        , Widget.muted (String.join ", " container.ports)
                                                        , Widget.muted (brief container.started)
                                                        , Widget.menu (( "Logs and inspect", Go (AtContainer container.id) ) :: offers container)
                                                        ]
                                                    )
                                                    found
                                                )

                                        Feed.Refused error ->
                                            Widget.notification Widget.Error "Docker did not list containers" (Json.Encode.encode 0 error)

                                        Feed.Garbled report ->
                                            Widget.notification Widget.Error "Docker's containers did not fit" report
                                  )
                                , ( "Images"
                                  , case model.images of
                                        Feed.Ready images ->
                                            Widget.table [ "Repository", "Id", "Created", "Size", "Used by" ]
                                                (List.map
                                                    (\image ->
                                                        [ Widget.column (List.map Widget.code image.tags)
                                                        , Widget.muted image.id
                                                        , Widget.muted (brief image.created)
                                                        , Widget.text (megabytes image.size)
                                                        , Widget.muted (containers |> List.filter (\container -> List.member container.image image.tags) |> List.map .name |> String.join ", ")
                                                        ]
                                                    )
                                                    images
                                                )

                                        Feed.Waiting ->
                                            Widget.skeleton 5

                                        Feed.Refused error ->
                                            Widget.notification Widget.Error "Docker did not list images" (Json.Encode.encode 0 error)

                                        Feed.Garbled report ->
                                            Widget.notification Widget.Error "Docker's images did not fit" report
                                  )
                                ]
                           ]
                    )
            }

        containerPage id =
            case List.head (List.filter (\container -> container.id == id) containers) of
                Just container ->
                    { title = container.name
                    , subtitle = container.image
                    , actions = List.map (\( label, msg ) -> Widget.button label msg) (offers container)
                    , body =
                        Widget.column
                            (Widget.breadcrumb [ ( "Docker", Go Lists ), ( container.name, Go (AtContainer id) ) ]
                                :: outcome
                                ++ [ Widget.tabs
                                        [ ( "Logs"
                                          , case model.logs of
                                                Feed.Ready lines ->
                                                    Widget.code (String.join "\n" lines)

                                                Feed.Waiting ->
                                                    Widget.skeleton 5

                                                Feed.Refused error ->
                                                    Widget.notification Widget.Error "No logs" (Json.Encode.encode 0 error)

                                                Feed.Garbled report ->
                                                    Widget.notification Widget.Error "The logs did not fit" report
                                          )
                                        , ( "Inspect"
                                          , Widget.keyValueWith
                                                [ ( "Status", powerTag container.power )
                                                , ( "Id", Widget.code container.id )
                                                , ( "Image", Widget.code container.image )
                                                , ( "Ports", Widget.text (String.join ", " container.ports) )
                                                , ( "Networks", Widget.text (String.join ", " container.networks) )
                                                , ( "Created", Widget.text (brief container.created) )
                                                , ( "Started", Widget.text (brief container.started) )
                                                , ( "Finished"
                                                  , Widget.text
                                                        (case container.power of
                                                            Up ->
                                                                "—"

                                                            _ ->
                                                                brief container.finished
                                                        )
                                                  )
                                                , ( "Restarts", Widget.text (String.fromInt container.restarts) )
                                                ]
                                          )
                                        ]
                                   ]
                            )
                    }

                Nothing ->
                    { title = id, subtitle = "Container", actions = [], body = Widget.column [ Widget.breadcrumb [ ( "Docker", Go Lists ) ], Widget.skeleton 4 ] }

        chosen =
            case model.place of
                Lists ->
                    lists

                AtContainer id ->
                    containerPage id
    in
    Widget.screen "Docker" (Widget.page { title = chosen.title, subtitle = chosen.subtitle, actions = chosen.actions, body = Widget.column (chosen.body :: dialog) })
