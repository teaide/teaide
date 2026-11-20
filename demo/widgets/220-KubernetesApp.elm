module KubernetesApp exposing (main)

import Bus
import Feed
import Json.Decode
import Json.Encode
import Live
import Kubernetes
import Widget


type alias Pod =
    { name : String, ready : String, status : String, restarts : Int, age : String, node : String, namespace : String }


type alias Workload =
    { name : String, ready : String, upToDate : Int, available : Int, age : String, namespace : String }


{-| Whether an event is routine or a warning.
-}
type Severity
    = Normal
    | Warning


type alias Event =
    { severity : Severity, reason : String, object : String, message : String, time : String }


{-| What pods_get tells of a pod's one container: running, or waiting after it ended.
-}
type Container
    = Running { name : String, image : String, restarts : Int }
    | Waiting { name : String, image : String, restarts : Int, reason : String, lastExit : String }


type alias PodDetail =
    { name : String, node : String, ip : String, phase : String, started : String, owner : String, containers : List Container }


type alias WorkloadDetail =
    { name : String, replicas : Int, ready : Int, image : String, strategy : String, condition : String }


{-| Where the person is: a namespace's workloads, one pod, or one deployment.
-}
type Place
    = Overview
    | AtPod String
    | AtWorkload String


{-| Which log the pod page shows.
-}
type Log
    = Current
    | Previous


{-| A change the person asks the cluster for.
-}
type Action
    = DeletePod String
    | Scale String Int


type Step
    = Idle
    | Confirming Action
    | Applying Action
    | Done Action
    | Denied Action String


type alias Model =
    { namespaces : Feed.Feed (List String)
    , picked : Maybe String
    , pods : Feed.Feed (List Pod)
    , workloads : Feed.Feed (List Workload)
    , events : Feed.Feed (List Event)
    , place : Place
    , pod : Feed.Feed PodDetail
    , workload : Feed.Feed WorkloadDetail
    , log : Log
    , lines : Feed.Feed String
    , step : Step
    }


type Msg
    = GotNamespaces Json.Decode.Value
    | GotPods Json.Decode.Value
    | GotWorkloads Json.Decode.Value
    | GotEvents Json.Decode.Value
    | GotPod Json.Decode.Value
    | GotWorkload Json.Decode.Value
    | GotLines Json.Decode.Value
    | Pick String
    | Go Place
    | ShowLog Log
    | Ask Action
    | Replicas Float
    | Dismiss
    | Confirm
    | Ran Action (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init =
            ( { namespaces = Feed.Waiting
              , picked = Nothing
              , pods = Feed.Waiting
              , workloads = Feed.Waiting
              , events = Feed.Waiting
              , place = Overview
              , pod = Feed.Waiting
              , workload = Feed.Waiting
              , log = Current
              , lines = Feed.Waiting
              , step = Idle
              }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


items : Json.Decode.Decoder a -> Json.Decode.Decoder (List a)
items decoder =
    Json.Decode.oneOf [ Json.Decode.field "items" (Json.Decode.list decoder), Json.Decode.list decoder ]


text : String -> Json.Decode.Decoder String
text key =
    Json.Decode.oneOf [ Json.Decode.field key Json.Decode.string, Json.Decode.field key Json.Decode.int |> Json.Decode.map String.fromInt, Json.Decode.succeed "" ]


namespace : Model -> Maybe String
namespace model =
    case model.picked of
        Just name ->
            Just name

        Nothing ->
            let
                names =
                    Feed.withDefault [] model.namespaces
            in
            names
                |> List.filter (\name -> not (List.member name [ "default", "kube-system", "kube-public", "kube-node-lease" ]))
                |> List.head
                |> Maybe.map Just
                |> Maybe.withDefault (List.head names)


subscriptions : Model -> Sub Msg
subscriptions model =
    let
        reading space =
            let
                inSpace pairs =
                    Json.Encode.object (( "namespace", Json.Encode.string space ) :: pairs)
            in
            [ Kubernetes.resourcesListFeed (inSpace [ ( "apiVersion", Json.Encode.string "v1" ), ( "kind", Json.Encode.string "Pod" ) ]) GotPods
            , Kubernetes.resourcesListFeed (inSpace [ ( "apiVersion", Json.Encode.string "apps/v1" ), ( "kind", Json.Encode.string "Deployment" ) ]) GotWorkloads
            , Kubernetes.eventsListFeed (inSpace []) GotEvents
            ]
                ++ (case model.place of
                        Overview ->
                            []

                        AtPod name ->
                            [ Kubernetes.podsGetFeed (inSpace [ ( "name", Json.Encode.string name ) ]) GotPod
                            , Kubernetes.podsLogFeed
                                (inSpace
                                    [ ( "name", Json.Encode.string name )
                                    , ( "tail", Json.Encode.int 100 )
                                    , ( "previous"
                                      , Json.Encode.bool
                                            (case model.log of
                                                Current ->
                                                    False

                                                Previous ->
                                                    True
                                            )
                                      )
                                    ]
                                )
                                GotLines
                            ]

                        AtWorkload name ->
                            [ Kubernetes.resourcesGetFeed (inSpace [ ( "apiVersion", Json.Encode.string "apps/v1" ), ( "kind", Json.Encode.string "Deployment" ), ( "name", Json.Encode.string name ) ]) GotWorkload ]
                   )
    in
    Sub.batch (Kubernetes.namespacesListFeed (Json.Encode.object []) GotNamespaces :: (namespace model |> Maybe.map reading |> Maybe.withDefault []))


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotNamespaces value ->
            ( { model | namespaces = Feed.decode (items (Json.Decode.field "Name" Json.Decode.string)) value }, Cmd.none )

        GotPods value ->
            ( { model
                | pods =
                    Feed.decode
                        (items
                            (Json.Decode.map7 Pod
                                (Json.Decode.field "Name" Json.Decode.string)
                                (text "Ready")
                                (text "Status")
                                (text "Restarts" |> Json.Decode.map (\shown -> String.words shown |> List.head |> Maybe.andThen String.toInt |> Maybe.withDefault 0))
                                (text "Age")
                                (text "Node")
                                (text "Namespace")
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotWorkloads value ->
            ( { model
                | workloads =
                    Feed.decode
                        (items
                            (Json.Decode.map6 Workload
                                (Json.Decode.field "Name" Json.Decode.string)
                                (text "Ready")
                                (text "Up-to-date" |> Json.Decode.map (\shown -> String.toInt shown |> Maybe.withDefault 0))
                                (text "Available" |> Json.Decode.map (\shown -> String.toInt shown |> Maybe.withDefault 0))
                                (text "Age")
                                (text "Namespace")
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotEvents value ->
            ( { model
                | events =
                    Feed.decode
                        (items
                            (Json.Decode.map5 Event
                                (text "Type"
                                    |> Json.Decode.map
                                        (\kind ->
                                            if kind == "Warning" then
                                                Warning

                                            else
                                                Normal
                                        )
                                )
                                (text "Reason")
                                (text "InvolvedObject")
                                (text "Message")
                                (text "Timestamp")
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotPod value ->
            let
                container =
                    Json.Decode.map5
                        (\name image restarts waiting lastExit ->
                            case waiting of
                                Just reason ->
                                    Waiting { name = name, image = image, restarts = restarts, reason = reason, lastExit = lastExit }

                                Nothing ->
                                    Running { name = name, image = image, restarts = restarts }
                        )
                        (Json.Decode.field "name" Json.Decode.string)
                        (text "image")
                        (Json.Decode.oneOf [ Json.Decode.field "restartCount" Json.Decode.int, Json.Decode.succeed 0 ])
                        (Json.Decode.maybe (Json.Decode.at [ "state", "waiting", "reason" ] Json.Decode.string))
                        (Json.Decode.oneOf
                            [ Json.Decode.map2 (\reason code -> reason ++ ", exit code " ++ String.fromInt code)
                                (Json.Decode.at [ "lastState", "terminated", "reason" ] Json.Decode.string)
                                (Json.Decode.at [ "lastState", "terminated", "exitCode" ] Json.Decode.int)
                            , Json.Decode.succeed ""
                            ]
                        )
            in
            ( { model
                | pod =
                    Feed.decode
                        (Json.Decode.map7 PodDetail
                            (Json.Decode.at [ "metadata", "name" ] Json.Decode.string)
                            (Json.Decode.oneOf [ Json.Decode.at [ "spec", "nodeName" ] Json.Decode.string, Json.Decode.succeed "" ])
                            (Json.Decode.oneOf [ Json.Decode.at [ "status", "podIP" ] Json.Decode.string, Json.Decode.succeed "" ])
                            (Json.Decode.oneOf [ Json.Decode.at [ "status", "phase" ] Json.Decode.string, Json.Decode.succeed "" ])
                            (Json.Decode.oneOf [ Json.Decode.at [ "status", "startTime" ] Json.Decode.string, Json.Decode.succeed "" ])
                            (Json.Decode.oneOf [ Json.Decode.at [ "metadata", "ownerReferences" ] (Json.Decode.index 0 (Json.Decode.map2 (\kind name -> kind ++ "/" ++ name) (Json.Decode.field "kind" Json.Decode.string) (Json.Decode.field "name" Json.Decode.string))), Json.Decode.succeed "" ])
                            (Json.Decode.oneOf [ Json.Decode.at [ "status", "containerStatuses" ] (Json.Decode.list container), Json.Decode.succeed [] ])
                        )
                        value
              }
            , Cmd.none
            )

        GotWorkload value ->
            ( { model
                | workload =
                    Feed.decode
                        (Json.Decode.map6 WorkloadDetail
                            (Json.Decode.at [ "metadata", "name" ] Json.Decode.string)
                            (Json.Decode.oneOf [ Json.Decode.at [ "spec", "replicas" ] Json.Decode.int, Json.Decode.succeed 0 ])
                            (Json.Decode.oneOf [ Json.Decode.at [ "status", "readyReplicas" ] Json.Decode.int, Json.Decode.succeed 0 ])
                            (Json.Decode.oneOf [ Json.Decode.at [ "spec", "template", "spec", "containers" ] (Json.Decode.index 0 (Json.Decode.field "image" Json.Decode.string)), Json.Decode.succeed "" ])
                            (Json.Decode.oneOf [ Json.Decode.at [ "spec", "strategy", "type" ] Json.Decode.string, Json.Decode.succeed "" ])
                            (Json.Decode.oneOf [ Json.Decode.at [ "status", "conditions" ] (Json.Decode.index 0 (Json.Decode.field "message" Json.Decode.string)), Json.Decode.succeed "" ])
                        )
                        value
              }
            , Cmd.none
            )

        GotLines value ->
            ( { model | lines = Feed.decode (Json.Decode.oneOf [ Json.Decode.string, Json.Decode.field "text" Json.Decode.string ]) value }, Cmd.none )

        Pick name ->
            ( { model | picked = Just name, place = Overview, pods = Feed.Waiting, workloads = Feed.Waiting, events = Feed.Waiting }, Cmd.none )

        Go place ->
            ( { model
                | place = place
                , pod = Feed.Waiting
                , workload = Feed.Waiting
                , lines = Feed.Waiting
                , log = Current
                , step =
                    case model.step of
                        Applying action ->
                            Applying action

                        _ ->
                            Idle
              }
            , Cmd.none
            )

        ShowLog log ->
            ( { model | log = log, lines = Feed.Waiting }, Cmd.none )

        Ask action ->
            ( { model | step = Confirming action }, Cmd.none )

        Replicas count ->
            case model.step of
                Confirming (Scale name _) ->
                    ( { model | step = Confirming (Scale name (round count)) }, Cmd.none )

                _ ->
                    ( model, Cmd.none )

        Dismiss ->
            ( { model | step = Idle }, Cmd.none )

        Confirm ->
            case model.step of
                Confirming action ->
                    let
                        space =
                            namespace model |> Maybe.withDefault "default"
                    in
                    ( { model | step = Applying action }
                    , Live.attempt (Ran action)
                        (case action of
                            DeletePod name ->
                                Kubernetes.podsDelete (Json.Encode.object [ ( "name", Json.Encode.string name ), ( "namespace", Json.Encode.string space ) ])

                            Scale name count ->
                                Kubernetes.resourcesScale
                                    (Json.Encode.object
                                        [ ( "apiVersion", Json.Encode.string "apps/v1" )
                                        , ( "kind", Json.Encode.string "Deployment" )
                                        , ( "name", Json.Encode.string name )
                                        , ( "namespace", Json.Encode.string space )
                                        , ( "scale", Json.Encode.int count )
                                        ]
                                    )
                        )
                    )

                _ ->
                    ( model, Cmd.none )

        Ran (DeletePod name) (Ok _) ->
            ( { model | step = Done (DeletePod name), place = Overview }, Cmd.none )

        Ran action (Ok _) ->
            ( { model | step = Done action }, Cmd.none )

        Ran action (Err why) ->
            ( { model | step = Denied action why }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        space =
            namespace model |> Maybe.withDefault ""

        pods =
            Feed.withDefault [] model.pods

        events =
            Feed.withDefault [] model.events

        described action =
            case action of
                DeletePod name ->
                    "Delete pod " ++ name

                Scale name count ->
                    "Scale " ++ name ++ " to " ++ String.fromInt count

        broken what data draw =
            case data of
                Feed.Waiting ->
                    Widget.skeleton 4

                Feed.Ready value ->
                    draw value

                Feed.Refused error ->
                    Widget.notification Widget.Error ("Kubernetes did not return " ++ what) (Json.Encode.encode 0 error)

                Feed.Garbled report ->
                    Widget.notification Widget.Error ("Kubernetes's " ++ what ++ " did not fit") report

        outcome =
            case model.step of
                Applying action ->
                    [ Widget.loading Widget.Active (described action ++ ": waiting for confirmation") ]

                Done action ->
                    [ Widget.notification Widget.Success (described action) "The cluster accepted the change" ]

                Denied action why ->
                    [ Widget.notification Widget.Error (described action ++ " was refused") why ]

                _ ->
                    []

        dialog =
            case model.step of
                Confirming (DeletePod name) ->
                    [ Widget.dangerDialog
                        { title = "Delete pod"
                        , open = Widget.On
                        , body = Widget.text ("The pod " ++ name ++ " in " ++ space ++ " is deleted; its ReplicaSet starts a fresh one.")
                        , confirm = "Delete"
                        , onConfirm = Confirm
                        , onClose = Dismiss
                        }
                    ]

                Confirming (Scale name count) ->
                    [ Widget.dialog
                        { title = "Scale " ++ name
                        , open = Widget.On
                        , body = Widget.number "Replicas" { value = toFloat count, min = 0, max = 8, step = 1 } Replicas
                        , confirm = "Scale"
                        , onConfirm = Confirm
                        , onClose = Dismiss
                        }
                    ]

                _ ->
                    []

        statusTag status =
            case status of
                "Running" ->
                    Widget.status Bus.Done "Running"

                "Completed" ->
                    Widget.status Bus.Done "Completed"

                "Pending" ->
                    Widget.status Bus.Queued "Pending"

                "ContainerCreating" ->
                    Widget.status Bus.Queued "ContainerCreating"

                other ->
                    Widget.status Bus.Failed other

        podTable shown =
            Widget.table [ "Pod", "Ready", "Status", "Restarts", "Age", "Node", "" ]
                (List.map
                    (\pod ->
                        [ Widget.link pod.name (Go (AtPod pod.name))
                        , Widget.text pod.ready
                        , statusTag pod.status
                        , if pod.restarts > 0 then
                            Widget.toned Widget.Danger (String.fromInt pod.restarts)

                          else
                            Widget.muted "0"
                        , Widget.muted pod.age
                        , Widget.muted pod.node
                        , Widget.menu [ ( "Logs", Go (AtPod pod.name) ), ( "Delete", Ask (DeletePod pod.name) ) ]
                        ]
                    )
                    shown
                )

        eventTable shown =
            if List.isEmpty shown then
                Widget.emptyState Widget.NoData "No events" "Nothing happened here lately." []

            else
                Widget.table [ "Type", "Reason", "Object", "Message", "Time" ]
                    (List.map
                        (\event ->
                            [ case event.severity of
                                Warning ->
                                    Widget.tag Widget.Red "Warning"

                                Normal ->
                                    Widget.tag Widget.Gray "Normal"
                            , Widget.text event.reason
                            , Widget.code event.object
                            , Widget.text event.message
                            , Widget.muted event.time
                            ]
                        )
                        shown
                    )

        crumbs trail =
            Widget.breadcrumb (( space, Go Overview ) :: trail)

        overview =
            { title = "Kubernetes"
            , subtitle = "Namespace " ++ space ++ " · " ++ String.fromInt (List.length pods) ++ " pods"
            , actions = []
            , body =
                Widget.column
                    (outcome
                        ++ [ Widget.dropdown "Namespace" (Feed.withDefault [] model.namespaces) space Pick
                           , Widget.dashboard
                                [ Widget.metric "Pods" (toFloat (List.length pods))
                                , Widget.tonedMetric Widget.Danger "Not ready" (toFloat (List.length (List.filter (\pod -> pod.status /= "Running" || String.startsWith "0/" pod.ready) pods))) ""
                                , Widget.metric "Restarts" (toFloat (List.sum (List.map .restarts pods)))
                                , Widget.tonedMetric Widget.Attention "Warnings" (toFloat (List.length (List.filter (\event -> event.severity == Warning) events))) ""
                                ]
                           , Widget.tabs
                                [ ( "Workloads"
                                  , broken "deployments" model.workloads
                                        (\workloads ->
                                            Widget.table [ "Deployment", "Ready", "Up-to-date", "Available", "Age", "" ]
                                                (List.map
                                                    (\workload ->
                                                        [ Widget.link workload.name (Go (AtWorkload workload.name))
                                                        , if String.startsWith (String.fromInt workload.available ++ "/") workload.ready then
                                                            Widget.text workload.ready

                                                          else
                                                            Widget.toned Widget.Danger workload.ready
                                                        , Widget.muted (String.fromInt workload.upToDate)
                                                        , Widget.muted (String.fromInt workload.available)
                                                        , Widget.muted workload.age
                                                        , Widget.button "Scale" (Ask (Scale workload.name workload.upToDate))
                                                        ]
                                                    )
                                                    workloads
                                                )
                                        )
                                  )
                                , ( "Pods", broken "pods" model.pods podTable )
                                , ( "Events", broken "events" model.events eventTable )
                                ]
                           ]
                    )
            }

        podPage name =
            { title = name
            , subtitle = "Pod in " ++ space
            , actions = [ Widget.tonedButton Widget.Danger "Delete pod" (Ask (DeletePod name)) ]
            , body =
                Widget.column
                    (crumbs [ ( name, Go (AtPod name) ) ]
                        :: outcome
                        ++ [ broken "the pod" model.pod
                                (\pod ->
                                    Widget.column
                                        (List.filterMap
                                            (\container ->
                                                case container of
                                                    Waiting found ->
                                                        Just (Widget.notification Widget.Error (found.name ++ ": " ++ found.reason) ("Last state: " ++ found.lastExit ++ " · restarted " ++ String.fromInt found.restarts ++ " times"))

                                                    Running _ ->
                                                        Nothing
                                            )
                                            pod.containers
                                            ++ [ Widget.keyValueWith
                                                    ([ ( "Phase", statusTag pod.phase )
                                                     , ( "Node", Widget.text pod.node )
                                                     , ( "IP", Widget.text pod.ip )
                                                     , ( "Started", Widget.text pod.started )
                                                     , ( "Controlled by", Widget.code pod.owner )
                                                     ]
                                                        ++ List.map
                                                            (\container ->
                                                                case container of
                                                                    Running found ->
                                                                        ( "Container " ++ found.name, Widget.text (found.image ++ " · running · " ++ String.fromInt found.restarts ++ " restarts") )

                                                                    Waiting found ->
                                                                        ( "Container " ++ found.name, Widget.text (found.image ++ " · " ++ found.reason ++ " · " ++ String.fromInt found.restarts ++ " restarts") )
                                                            )
                                                            pod.containers
                                                    )
                                               ]
                                        )
                                )
                           , Widget.tabs
                                [ ( "Logs"
                                  , Widget.column
                                        [ Widget.dropdown "Container log"
                                            [ "Current", "Previous" ]
                                            (case model.log of
                                                Current ->
                                                    "Current"

                                                Previous ->
                                                    "Previous"
                                            )
                                            (\label ->
                                                if label == "Previous" then
                                                    ShowLog Previous

                                                else
                                                    ShowLog Current
                                            )
                                        , broken "the log" model.lines (\lines -> Widget.code lines)
                                        ]
                                  )
                                , ( "Events", eventTable (List.filter (\event -> event.object == "Pod/" ++ name) events) )
                                ]
                           ]
                    )
            }

        workloadPage name =
            { title = name
            , subtitle = "Deployment in " ++ space
            , actions =
                case model.workload of
                    Feed.Ready found ->
                        [ Widget.tonedButton Widget.Accent "Scale" (Ask (Scale name found.replicas)) ]

                    _ ->
                        []
            , body =
                Widget.column
                    (crumbs [ ( name, Go (AtWorkload name) ) ]
                        :: outcome
                        ++ [ broken "the deployment" model.workload
                                (\found ->
                                    Widget.keyValue
                                        [ ( "Replicas", String.fromInt found.ready ++ " ready of " ++ String.fromInt found.replicas )
                                        , ( "Image", found.image )
                                        , ( "Strategy", found.strategy )
                                        , ( "Available", found.condition )
                                        ]
                                )
                           , Widget.card "Pods" (podTable (List.filter (\pod -> String.startsWith (name ++ "-") pod.name) pods)) []
                           ]
                    )
            }

        chosen =
            case model.place of
                Overview ->
                    overview

                AtPod name ->
                    podPage name

                AtWorkload name ->
                    workloadPage name
    in
    Widget.screen "Kubernetes" (Widget.page { title = chosen.title, subtitle = chosen.subtitle, actions = chosen.actions, body = Widget.column (chosen.body :: dialog) })
