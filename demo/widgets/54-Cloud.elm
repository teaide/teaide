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
    { id : String, name : String, kind : String, zone : String, address : String, power : Power }


type alias Zone =
    { name : String, plan : String, requests : Int, threats : Int, lastPurge : String }


type alias Container =
    { name : String, image : String, status : String, ports : String, power : Power }


type alias Deployment =
    { name : String, replicas : Int, ready : Int, namespace : String }


{-| What the person asked the cloud to do.
-}
type Action
    = Start String
    | Purge String
    | Restart String
    | Scale Deployment Int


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
    = GotAws (Result String Decode.Value)
    | GotZones (Feed (List Zone))
    | GotContainers (Feed (List Container))
    | GotDeployments (Feed (List Deployment))
    | Run Action
    | Ran Action (Result String Decode.Value)


main =
    Live.program
        { init =
            ( { alarms = Waiting, instances = Waiting, zones = Waiting, containers = Waiting, deployments = Waiting, outcome = Quiet }
            , Live.attempt GotAws (Aws.awsRunScript (Encode.object [ ( "code", Encode.string inventory ) ]))
            )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


inventory : String
inventory =
    String.join "\n"
        [ "result = {"
        , "  \"instances\": await call_boto3(service_name=\"ec2\", operation_name=\"DescribeInstances\"),"
        , "  \"alarms\": await call_boto3(service_name=\"cloudwatch\", operation_name=\"DescribeAlarms\", params={\"StateValue\": \"ALARM\"}),"
        , "}"
        , "result"
        ]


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
        [ Cloudflare.zonesListFeed none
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
        , Docker.listContainersFeed (Encode.object [ ( "all", Encode.bool True ) ])
            (\value ->
                let
                    container =
                        Decode.map5 Container
                            (Decode.field "name" Decode.string)
                            (Decode.oneOf [ Decode.at [ "config", "image" ] Decode.string, Decode.succeed "" ])
                            (Decode.field "status" Decode.string)
                            (Decode.oneOf [ Decode.at [ "state", "StartedAt" ] Decode.string |> Decode.map (\stamp -> String.left 16 (String.replace "T" " " stamp)), Decode.succeed "" ])
                            (Decode.map2
                                (\status code ->
                                    case status of
                                        "running" ->
                                            Up

                                        _ ->
                                            Down (status ++ " (" ++ String.fromInt code ++ ")")
                                )
                                (Decode.field "status" Decode.string)
                                (Decode.oneOf [ Decode.at [ "state", "ExitCode" ] Decode.int, Decode.succeed 0 ])
                            )
                in
                GotContainers (feed (Decode.oneOf [ Decode.field "result" (Decode.list container), Decode.list container ]) value)
            )
        , Kubernetes.resourcesListFeed (Encode.object [ ( "apiVersion", Encode.string "apps/v1" ), ( "kind", Encode.string "Deployment" ) ])
            (\value ->
                let
                    count key =
                        Decode.oneOf [ Decode.field key Decode.int, Decode.field key Decode.string |> Decode.map (\shown -> String.toInt shown |> Maybe.withDefault 0) ]

                    deployment =
                        Decode.map4 Deployment (Decode.field "Name" Decode.string) (count "Up-to-date") (count "Available") (Decode.field "Namespace" Decode.string)
                in
                GotDeployments (feed (Decode.oneOf [ Decode.field "items" (Decode.list deployment), Decode.list deployment ]) value)
            )
        ]


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotAws (Ok value) ->
            let
                text path =
                    Decode.oneOf [ Decode.at path Decode.string, Decode.succeed "" ]

                alarm =
                    Decode.map5 Alarm
                        (Decode.field "AlarmName" Decode.string)
                        (text [ "Namespace" ])
                        (text [ "MetricName" ])
                        (text [ "AlarmDescription" ])
                        (text [ "StateUpdatedTimestamp" ] |> Decode.map (\stamp -> String.slice 11 16 stamp))

                instance =
                    Decode.map6 Instance
                        (Decode.field "InstanceId" Decode.string)
                        (Decode.oneOf
                            [ Decode.field "Tags" (Decode.list (Decode.map2 Tuple.pair (Decode.field "Key" Decode.string) (Decode.field "Value" Decode.string)))
                                |> Decode.map (\tags -> tags |> List.filter (\( key, _ ) -> key == "Name") |> List.map Tuple.second |> List.head |> Maybe.withDefault "")
                            , Decode.succeed ""
                            ]
                        )
                        (text [ "InstanceType" ])
                        (text [ "Placement", "AvailabilityZone" ])
                        (text [ "PrivateIpAddress" ])
                        (text [ "State", "Name" ]
                            |> Decode.map
                                (\state ->
                                    case state of
                                        "running" ->
                                            Up

                                        _ ->
                                            Down state
                                )
                        )
            in
            ( { model
                | alarms = feed (Decode.at [ "return_value", "alarms", "MetricAlarms" ] (Decode.list alarm)) value
                , instances = feed (Decode.at [ "return_value", "instances", "Reservations" ] (Decode.list (Decode.field "Instances" (Decode.list instance))) |> Decode.map List.concat) value
              }
            , Cmd.none
            )

        GotAws (Err why) ->
            ( { model | alarms = Broken why, instances = Broken why }, Cmd.none )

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
                        Aws.awsRunScript
                            (Encode.object
                                [ ( "code"
                                  , Encode.string
                                        ("result = await call_boto3(service_name=\"ec2\", operation_name=\"StartInstances\", params={\"InstanceIds\": [\"" ++ id ++ "\"]})\nresult")
                                  )
                                ]
                            )

                    Purge zone ->
                        Cloudflare.purgeCache (Encode.object [ ( "zone", Encode.string zone ) ])

                    Restart name ->
                        Docker.startContainer (Encode.object [ ( "container_id", Encode.string name ) ])

                    Scale deployment replicas ->
                        Kubernetes.resourcesScale
                            (Encode.object
                                [ ( "apiVersion", Encode.string "apps/v1" )
                                , ( "kind", Encode.string "Deployment" )
                                , ( "name", Encode.string deployment.name )
                                , ( "namespace", Encode.string deployment.namespace )
                                , ( "scale", Encode.int replicas )
                                ]
                            )
                )
            )

        Ran (Start id) (Ok _) ->
            ( { model | outcome = Did (Start id) }, Live.attempt GotAws (Aws.awsRunScript (Encode.object [ ( "code", Encode.string inventory ) ])) )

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
            Widget.emptyState Widget.Unexpected "Could not read" why []


view : Model -> Widget.Widget Msg
view model =
    let
        described action =
            case action of
                Start id ->
                    "AWS: start " ++ id

                Purge zone ->
                    "Cloudflare: purge cache for " ++ zone

                Restart name ->
                    "Docker: start " ++ name

                Scale deployment replicas ->
                    "Kubernetes: " ++ deployment.name ++ " → " ++ String.fromInt replicas ++ " replicas"

        outcome =
            case model.outcome of
                Quiet ->
                    []

                Asking action ->
                    [ Widget.loading Widget.Active (described action ++ ": waiting for confirmation") ]

                Did action ->
                    [ Widget.notification Widget.Success (described action) "done" ]

                Refused action why ->
                    [ Widget.notification Widget.Error (described action) why ]

        power value =
            case value of
                Up ->
                    Widget.tag Widget.Green "running"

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
                    [ Widget.tonedButton Widget.Muted "−1" (Run (Scale deployment (deployment.replicas - 1))) ]

                  else
                    []
                 )
                    ++ (if deployment.replicas < 8 then
                            [ Widget.tonedButton Widget.Muted "+1" (Run (Scale deployment (deployment.replicas + 1))) ]

                        else
                            []
                       )
                )
    in
    Widget.screen "Cloud"
        (Widget.page
            { title = "Cloud"
            , subtitle = "AWS, Cloudflare, Docker and Kubernetes prod"
            , actions = []
            , body =
                Widget.column
                    (outcome
                        ++ [ Widget.dashboard
                                [ shown (\alarms -> Widget.metric "CloudWatch alarms" (toFloat (List.length alarms))) model.alarms
                                , shown (\deployments -> Widget.metric "Pods not ready" (toFloat (List.sum (List.map (\one -> one.replicas - one.ready) deployments)))) model.deployments
                                , shown (\instances -> Widget.metric "Instances stopped" (toFloat (List.length (List.filter (\one -> one.power /= Up) instances)))) model.instances
                                , shown (\containers -> Widget.metric "Containers down" (toFloat (List.length (List.filter (\one -> one.power /= Up) containers)))) model.containers
                                ]
                           , Widget.grid
                                [ ( 8
                                  , Widget.card "AWS: alarms firing"
                                        (shown
                                            (\alarms ->
                                                Widget.table [ "Alarm", "Metric", "Threshold", "Since" ]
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
                                  , Widget.card "Kubernetes: prod deployments"
                                        (shown
                                            (\deployments ->
                                                Widget.table [ "Deployment", "Ready", "Namespace", "Replicas" ]
                                                    (List.map
                                                        (\deployment ->
                                                            [ Widget.text deployment.name
                                                            , replicas deployment
                                                            , Widget.code deployment.namespace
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
                                  , Widget.card "AWS: EC2 instances"
                                        (shown
                                            (\instances ->
                                                Widget.table [ "Instance", "Type", "Zone", "Private IP", "State", "" ]
                                                    (List.map
                                                        (\instance ->
                                                            [ Widget.column [ Widget.text instance.name, Widget.muted instance.id ]
                                                            , Widget.muted instance.kind
                                                            , Widget.muted instance.zone
                                                            , Widget.muted instance.address
                                                            , power instance.power
                                                            , case instance.power of
                                                                Up ->
                                                                    Widget.muted ""

                                                                Down _ ->
                                                                    Widget.button "Start" (Run (Start instance.id))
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
                                  , Widget.card "Cloudflare: zones"
                                        (shown
                                            (\zones ->
                                                Widget.table [ "Zone", "Plan", "Requests per day", "Threats", "Cache purged", "" ]
                                                    (List.map
                                                        (\zone ->
                                                            [ Widget.text zone.name
                                                            , Widget.tag Widget.Blue zone.plan
                                                            , Widget.text (String.fromInt zone.requests)
                                                            , Widget.text (String.fromInt zone.threats)
                                                            , Widget.muted zone.lastPurge
                                                            , Widget.tonedButton Widget.Attention "Purge cache" (Run (Purge zone.name))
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
                           , Widget.card "Docker: local compose"
                                (shown
                                    (\containers ->
                                        Widget.table [ "Container", "Image", "Started", "State", "" ]
                                            (List.map
                                                (\container ->
                                                    [ Widget.text container.name
                                                    , Widget.code container.image
                                                    , Widget.muted container.ports
                                                    , power container.power
                                                    , case container.power of
                                                        Up ->
                                                            Widget.muted ""

                                                        Down _ ->
                                                            Widget.tonedButton Widget.Muted "Start" (Run (Restart container.name))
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
