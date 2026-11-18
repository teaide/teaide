module Cloud exposing (main)

import Aws
import Cloudflare
import Docker
import Json.Decode as Decode
import Json.Encode as Encode
import Kubernetes
import Live
import Widget


{-| A feed as it arrives: not yet, parsed, or unreadable.
-}
type Feed a
    = Waiting
    | Ready a
    | Broken String


type alias Alarm =
    { name : String, namespace : String, metric : String, threshold : String, since : String }


{-| Whether a machine or a container is up; a stopped one says why.
-}
type Power
    = Up
    | Down String


type alias Instance =
    { id : String, name : String, kind : String, zone : String, cpu : Int, power : Power }


type alias Zone =
    { name : String, plan : String, requests : Int, threats : Int, lastPurge : String }


type alias Container =
    { name : String, image : String, status : String, ports : String, power : Power }


type alias Deployment =
    { name : String, replicas : Int, ready : Int, image : String }


{-| What the person asked the cloud to do.
-}
type Action
    = Start String
    | Purge String
    | Restart String
    | Scale String Int


{-| The last action and how it ended.
-}
type Outcome
    = Quiet
    | Asking Action
    | Did Action
    | Refused Action String


type alias Model =
    { alarms : Feed (List Alarm)
    , instances : Feed (List Instance)
    , zones : Feed (List Zone)
    , containers : Feed (List Container)
    , deployments : Feed (List Deployment)
    , outcome : Outcome
    }


type Msg
    = GotAlarms (Feed (List Alarm))
    | GotInstances (Feed (List Instance))
    | GotZones (Feed (List Zone))
    | GotContainers (Feed (List Container))
    | GotDeployments (Feed (List Deployment))
    | Run Action
    | Ran Action (Result String Decode.Value)


main =
    Live.program
        { init =
            ( { alarms = Waiting, instances = Waiting, zones = Waiting, containers = Waiting, deployments = Waiting, outcome = Quiet }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


feed : Decode.Decoder a -> Decode.Value -> Feed a
feed decoder value =
    case Decode.decodeValue decoder value of
        Ok data ->
            Ready data

        Err problem ->
            Broken (Decode.errorToString problem)


subscriptions : Model -> Sub Msg
subscriptions _ =
    let
        none =
            Encode.object []
    in
    Sub.batch
        [ Aws.getActiveAlarmsFeed none
            (\value ->
                GotAlarms
                    (feed
                        (Decode.field "alarms"
                            (Decode.list
                                (Decode.map5 Alarm
                                    (Decode.field "name" Decode.string)
                                    (Decode.field "namespace" Decode.string)
                                    (Decode.field "metric" Decode.string)
                                    (Decode.field "threshold" Decode.string)
                                    (Decode.field "since" Decode.string)
                                )
                            )
                        )
                        value
                    )
            )
        , Aws.describeInstancesFeed none
            (\value ->
                GotInstances
                    (feed
                        (Decode.field "instances"
                            (Decode.list
                                (Decode.map6 Instance
                                    (Decode.field "id" Decode.string)
                                    (Decode.field "name" Decode.string)
                                    (Decode.field "type" Decode.string)
                                    (Decode.field "az" Decode.string)
                                    (Decode.field "cpu" Decode.int)
                                    (Decode.field "state" Decode.string
                                        |> Decode.map
                                            (\state ->
                                                case state of
                                                    "running" ->
                                                        Up

                                                    _ ->
                                                        Down state
                                            )
                                    )
                                )
                            )
                        )
                        value
                    )
            )
        , Cloudflare.zonesListFeed none
            (\value ->
                GotZones
                    (feed
                        (Decode.field "zones"
                            (Decode.list
                                (Decode.map5 Zone
                                    (Decode.field "name" Decode.string)
                                    (Decode.field "plan" Decode.string)
                                    (Decode.field "requests" Decode.int)
                                    (Decode.field "threats" Decode.int)
                                    (Decode.field "last_purge" Decode.string)
                                )
                            )
                        )
                        value
                    )
            )
        , Docker.listContainersFeed none
            (\value ->
                GotContainers
                    (feed
                        (Decode.field "containers"
                            (Decode.list
                                (Decode.map5 Container
                                    (Decode.field "name" Decode.string)
                                    (Decode.field "image" Decode.string)
                                    (Decode.field "status" Decode.string)
                                    (Decode.field "ports" Decode.string)
                                    (Decode.map2
                                        (\state status ->
                                            case state of
                                                "running" ->
                                                    Up

                                                _ ->
                                                    Down status
                                        )
                                        (Decode.field "state" Decode.string)
                                        (Decode.field "status" Decode.string)
                                    )
                                )
                            )
                        )
                        value
                    )
            )
        , Kubernetes.deploymentsListFeed none
            (\value ->
                GotDeployments
                    (feed
                        (Decode.field "deployments"
                            (Decode.list
                                (Decode.map4 Deployment
                                    (Decode.field "name" Decode.string)
                                    (Decode.field "replicas" Decode.int)
                                    (Decode.field "ready" Decode.int)
                                    (Decode.field "image" Decode.string)
                                )
                            )
                        )
                        value
                    )
            )
        ]


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotAlarms alarms ->
            ( { model | alarms = alarms }, Cmd.none )

        GotInstances instances ->
            ( { model | instances = instances }, Cmd.none )

        GotZones zones ->
            ( { model | zones = zones }, Cmd.none )

        GotContainers containers ->
            ( { model | containers = containers }, Cmd.none )

        GotDeployments deployments ->
            ( { model | deployments = deployments }, Cmd.none )

        Run action ->
            ( { model | outcome = Asking action }
            , Live.attempt (Ran action)
                (case action of
                    Start id ->
                        Aws.startInstances (Encode.object [ ( "instance_id", Encode.string id ) ])

                    Purge zone ->
                        Cloudflare.purgeCache (Encode.object [ ( "zone", Encode.string zone ) ])

                    Restart name ->
                        Docker.restartContainer (Encode.object [ ( "container_id", Encode.string name ) ])

                    Scale name replicas ->
                        Kubernetes.deploymentsScale (Encode.object [ ( "name", Encode.string name ), ( "replicas", Encode.int replicas ) ])
                )
            )

        Ran action (Ok _) ->
            ( { model | outcome = Did action }, Cmd.none )

        Ran action (Err why) ->
            ( { model | outcome = Refused action why }, Cmd.none )


shown : (a -> Widget.Widget Msg) -> Feed a -> Widget.Widget Msg
shown draw data =
    case data of
        Waiting ->
            Widget.skeleton 3

        Ready value ->
            draw value

        Broken why ->
            Widget.emptyState Widget.Unexpected "Не удалось прочитать" why []


view : Model -> Widget.Widget Msg
view model =
    let
        described action =
            case action of
                Start id ->
                    "AWS: запустить " ++ id

                Purge zone ->
                    "Cloudflare: сбросить кэш " ++ zone

                Restart name ->
                    "Docker: перезапустить " ++ name

                Scale name replicas ->
                    "Kubernetes: " ++ name ++ " → " ++ String.fromInt replicas ++ " реплик"

        outcome =
            case model.outcome of
                Quiet ->
                    []

                Asking action ->
                    [ Widget.loading Widget.Active (described action ++ ": ждёт подтверждения") ]

                Did action ->
                    [ Widget.notification Widget.Success (described action) "готово" ]

                Refused action why ->
                    [ Widget.notification Widget.Error (described action) why ]

        power value =
            case value of
                Up ->
                    Widget.tag Widget.Green "работает"

                Down why ->
                    Widget.tag Widget.Red why

        replicas deployment =
            if deployment.ready < deployment.replicas then
                Widget.tag Widget.Red (String.fromInt deployment.ready ++ "/" ++ String.fromInt deployment.replicas)

            else
                Widget.tag Widget.Green (String.fromInt deployment.ready ++ "/" ++ String.fromInt deployment.replicas)

        scale deployment =
            Widget.line
                ((if deployment.replicas > 0 then
                    [ Widget.tonedButton Widget.Muted "−1" (Run (Scale deployment.name (deployment.replicas - 1))) ]

                  else
                    []
                 )
                    ++ (if deployment.replicas < 8 then
                            [ Widget.tonedButton Widget.Muted "+1" (Run (Scale deployment.name (deployment.replicas + 1))) ]

                        else
                            []
                       )
                )
    in
    Widget.screen "Облако"
        (Widget.page
            { title = "Облако"
            , subtitle = "AWS, Cloudflare, Docker и Kubernetes prod"
            , actions = []
            , body =
                Widget.column
                    (outcome
                        ++ [ Widget.dashboard
                                [ shown (\alarms -> Widget.metric "Алармы CloudWatch" (toFloat (List.length alarms))) model.alarms
                                , shown (\deployments -> Widget.metric "Подов не готово" (toFloat (List.sum (List.map (\one -> one.replicas - one.ready) deployments)))) model.deployments
                                , shown (\instances -> Widget.metric "Инстансов остановлено" (toFloat (List.length (List.filter (\one -> one.power /= Up) instances)))) model.instances
                                , shown (\containers -> Widget.metric "Контейнеров упало" (toFloat (List.length (List.filter (\one -> one.power /= Up) containers)))) model.containers
                                ]
                           , Widget.grid
                                [ ( 8
                                  , Widget.card "AWS: сработавшие алармы"
                                        (shown
                                            (\alarms ->
                                                Widget.table [ "Аларм", "Метрика", "Порог", "С" ]
                                                    (List.map
                                                        (\alarm ->
                                                            [ Widget.line [ Widget.tag Widget.Red "ALARM", Widget.text alarm.name ]
                                                            , Widget.muted (alarm.namespace ++ " · " ++ alarm.metric)
                                                            , Widget.text alarm.threshold
                                                            , Widget.muted alarm.since
                                                            ]
                                                        )
                                                        alarms
                                                    )
                                            )
                                            model.alarms
                                        )
                                        []
                                  )
                                , ( 8
                                  , Widget.card "Kubernetes: деплойменты prod"
                                        (shown
                                            (\deployments ->
                                                Widget.table [ "Деплоймент", "Готово", "Образ", "Реплики" ]
                                                    (List.map
                                                        (\deployment ->
                                                            [ Widget.text deployment.name
                                                            , replicas deployment
                                                            , Widget.code deployment.image
                                                            , scale deployment
                                                            ]
                                                        )
                                                        deployments
                                                    )
                                            )
                                            model.deployments
                                        )
                                        []
                                  )
                                ]
                           , Widget.grid
                                [ ( 8
                                  , Widget.card "AWS: инстансы EC2"
                                        (shown
                                            (\instances ->
                                                Widget.table [ "Инстанс", "Тип", "Зона", "CPU", "Состояние", "" ]
                                                    (List.map
                                                        (\instance ->
                                                            [ Widget.column [ Widget.text instance.name, Widget.muted instance.id ]
                                                            , Widget.muted instance.kind
                                                            , Widget.muted instance.zone
                                                            , Widget.progress "" instance.cpu 100
                                                            , power instance.power
                                                            , case instance.power of
                                                                Up ->
                                                                    Widget.muted ""

                                                                Down _ ->
                                                                    Widget.button "Запустить" (Run (Start instance.id))
                                                            ]
                                                        )
                                                        instances
                                                    )
                                            )
                                            model.instances
                                        )
                                        []
                                  )
                                , ( 8
                                  , Widget.card "Cloudflare: зоны"
                                        (shown
                                            (\zones ->
                                                Widget.table [ "Зона", "План", "Запросов за сутки", "Угроз", "Кэш сброшен", "" ]
                                                    (List.map
                                                        (\zone ->
                                                            [ Widget.text zone.name
                                                            , Widget.tag Widget.Blue zone.plan
                                                            , Widget.text (String.fromInt zone.requests)
                                                            , Widget.text (String.fromInt zone.threats)
                                                            , Widget.muted zone.lastPurge
                                                            , Widget.tonedButton Widget.Attention "Сбросить кэш" (Run (Purge zone.name))
                                                            ]
                                                        )
                                                        zones
                                                    )
                                            )
                                            model.zones
                                        )
                                        []
                                  )
                                ]
                           , Widget.card "Docker: локальный compose"
                                (shown
                                    (\containers ->
                                        Widget.table [ "Контейнер", "Образ", "Порты", "Состояние", "" ]
                                            (List.map
                                                (\container ->
                                                    [ Widget.text container.name
                                                    , Widget.code container.image
                                                    , Widget.muted container.ports
                                                    , power container.power
                                                    , Widget.tonedButton Widget.Muted "Перезапустить" (Run (Restart container.name))
                                                    ]
                                                )
                                                containers
                                            )
                                    )
                                    model.containers
                                )
                                []
                           ]
                    )
            }
        )
