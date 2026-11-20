module AwsApp exposing (main)

import Aws
import Bus
import Json.Decode
import Json.Encode
import Live
import Widget


type alias Instance =
    { id : String, name : String, kind : String, zone : String, address : String, state : String, launched : String }


type alias Alarm =
    { name : String, state : String, namespace : String, metric : String, description : String, reason : String, since : String }


type alias Function =
    { name : String, runtime : String, memory : Int, timeout : Int, modified : String }


type alias Bucket =
    { name : String, created : String }


type alias Account =
    { id : String, arn : String, instances : List Instance, alarms : List Alarm, functions : List Function, buckets : List Bucket }


{-| What a script sent to aws___run_script has given so far.
-}
type Answer a
    = Asking
    | Answered a
    | Refused String


type alias Metric =
    { namespace : String, name : String }


{-| A change to an instance the person asks EC2 for.
-}
type Action
    = Start
    | Stop
    | Reboot


type Step
    = Idle
    | Confirming Action Instance
    | Running Action Instance
    | Done Action Instance
    | Denied Action Instance String


type alias Model =
    { account : Answer Account, watched : Maybe Metric, points : Answer (List Widget.Point), step : Step }


type Msg
    = GotAccount (Result String Json.Decode.Value)
    | Refresh
    | Watch Metric
    | GotPoints Metric (Result String Json.Decode.Value)
    | Ask Action Instance
    | Dismiss
    | Confirm
    | Ran Action Instance (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { account = Asking, watched = Nothing, points = Asking, step = Idle }, inventory )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


script : String -> Json.Encode.Value
script code =
    Json.Encode.object [ ( "code", Json.Encode.string code ) ]


boto : String -> String -> String -> String
boto service operation params =
    "await call_boto3(service_name=\"" ++ service ++ "\", operation_name=\"" ++ operation ++ "\", params=" ++ params ++ ")"


inventory : Cmd Msg
inventory =
    Live.attempt GotAccount
        (Aws.awsRunScript
            (script
                (String.join "\n"
                    [ "result = {"
                    , "  \"identity\": " ++ boto "sts" "GetCallerIdentity" "{}" ++ ","
                    , "  \"instances\": " ++ boto "ec2" "DescribeInstances" "{}" ++ ","
                    , "  \"alarms\": " ++ boto "cloudwatch" "DescribeAlarms" "{}" ++ ","
                    , "  \"functions\": " ++ boto "lambda" "ListFunctions" "{}" ++ ","
                    , "  \"buckets\": " ++ boto "s3" "ListBuckets" "{}" ++ ","
                    , "}"
                    , "result"
                    ]
                )
            )
        )


watch : Metric -> Cmd Msg
watch metric =
    Live.attempt (GotPoints metric)
        (Aws.awsRunScript
            (script
                ("result = "
                    ++ boto "cloudwatch"
                        "GetMetricStatistics"
                        (Json.Encode.encode 0
                            (Json.Encode.object
                                [ ( "Namespace", Json.Encode.string metric.namespace )
                                , ( "MetricName", Json.Encode.string metric.name )
                                , ( "Period", Json.Encode.int 600 )
                                , ( "Statistics", Json.Encode.list Json.Encode.string [ "Average" ] )
                                ]
                            )
                        )
                    ++ "\nresult"
                )
            )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotAccount (Ok value) ->
            let
                text path =
                    Json.Decode.oneOf [ Json.Decode.at path Json.Decode.string, Json.Decode.succeed "" ]

                number key =
                    Json.Decode.oneOf [ Json.Decode.field key Json.Decode.int, Json.Decode.succeed 0 ]

                instance =
                    Json.Decode.map7 Instance
                        (Json.Decode.field "InstanceId" Json.Decode.string)
                        (Json.Decode.oneOf
                            [ Json.Decode.field "Tags" (Json.Decode.list (Json.Decode.map2 Tuple.pair (Json.Decode.field "Key" Json.Decode.string) (Json.Decode.field "Value" Json.Decode.string)))
                                |> Json.Decode.map (\tags -> tags |> List.filter (\( key, _ ) -> key == "Name") |> List.map Tuple.second |> List.head |> Maybe.withDefault "")
                            , Json.Decode.succeed ""
                            ]
                        )
                        (text [ "InstanceType" ])
                        (text [ "Placement", "AvailabilityZone" ])
                        (text [ "PrivateIpAddress" ])
                        (text [ "State", "Name" ])
                        (text [ "LaunchTime" ])

                alarm =
                    Json.Decode.map7 Alarm
                        (Json.Decode.field "AlarmName" Json.Decode.string)
                        (text [ "StateValue" ])
                        (text [ "Namespace" ])
                        (text [ "MetricName" ])
                        (text [ "AlarmDescription" ])
                        (text [ "StateReason" ])
                        (text [ "StateUpdatedTimestamp" ])

                within key decoder =
                    Json.Decode.oneOf [ Json.Decode.at [ "return_value", key ] decoder, Json.Decode.succeed [] ]

                account =
                    Json.Decode.map6 Account
                        (text [ "return_value", "identity", "Account" ])
                        (text [ "return_value", "identity", "Arn" ])
                        (within "instances" (Json.Decode.field "Reservations" (Json.Decode.list (Json.Decode.field "Instances" (Json.Decode.list instance))) |> Json.Decode.map List.concat))
                        (within "alarms" (Json.Decode.field "MetricAlarms" (Json.Decode.list alarm)))
                        (within "functions"
                            (Json.Decode.field "Functions"
                                (Json.Decode.list
                                    (Json.Decode.map5 Function (Json.Decode.field "FunctionName" Json.Decode.string) (text [ "Runtime" ]) (number "MemorySize") (number "Timeout") (text [ "LastModified" ]))
                                )
                            )
                        )
                        (within "buckets" (Json.Decode.field "Buckets" (Json.Decode.list (Json.Decode.map2 Bucket (Json.Decode.field "Name" Json.Decode.string) (text [ "CreationDate" ])))))
            in
            case Json.Decode.decodeValue account value of
                Ok found ->
                    let
                        first =
                            found.alarms |> List.filter (\one -> one.state == "ALARM") |> List.head |> Maybe.map (\one -> { namespace = one.namespace, name = one.metric })
                    in
                    case ( model.watched, first ) of
                        ( Nothing, Just metric ) ->
                            ( { model | account = Answered found, watched = Just metric, points = Asking }, watch metric )

                        _ ->
                            ( { model | account = Answered found }, Cmd.none )

                Err problem ->
                    ( { model | account = Refused (Json.Decode.errorToString problem) }, Cmd.none )

        GotAccount (Err why) ->
            ( { model | account = Refused why }, Cmd.none )

        Refresh ->
            ( { model | account = Asking }, inventory )

        Watch metric ->
            ( { model | watched = Just metric, points = Asking }, watch metric )

        GotPoints metric result ->
            if model.watched == Just metric then
                ( { model
                    | points =
                        case result of
                            Ok value ->
                                Json.Decode.decodeValue
                                    (Json.Decode.at [ "return_value", "Datapoints" ]
                                        (Json.Decode.list
                                            (Json.Decode.map2 (\stamp average -> { group = metric.name, key = String.slice 11 16 stamp, value = average })
                                                (Json.Decode.field "Timestamp" Json.Decode.string)
                                                (Json.Decode.field "Average" Json.Decode.float)
                                            )
                                        )
                                    )
                                    value
                                    |> Result.map Answered
                                    |> Result.withDefault (Refused "The datapoints did not fit")

                            Err why ->
                                Refused why
                  }
                , Cmd.none
                )

            else
                ( model, Cmd.none )

        Ask action instance ->
            ( { model | step = Confirming action instance }, Cmd.none )

        Dismiss ->
            ( { model | step = Idle }, Cmd.none )

        Confirm ->
            case model.step of
                Confirming action instance ->
                    ( { model | step = Running action instance }
                    , Live.attempt (Ran action instance)
                        (Aws.awsRunScript
                            (script
                                ("result = "
                                    ++ boto "ec2"
                                        (case action of
                                            Start ->
                                                "StartInstances"

                                            Stop ->
                                                "StopInstances"

                                            Reboot ->
                                                "RebootInstances"
                                        )
                                        (Json.Encode.encode 0 (Json.Encode.object [ ( "InstanceIds", Json.Encode.list Json.Encode.string [ instance.id ] ) ]))
                                    ++ "\nresult"
                                )
                            )
                        )
                    )

                _ ->
                    ( model, Cmd.none )

        Ran action instance (Ok _) ->
            ( { model | step = Done action instance }, inventory )

        Ran action instance (Err why) ->
            ( { model | step = Denied action instance why }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        verb action =
            case action of
                Start ->
                    "Start"

                Stop ->
                    "Stop"

                Reboot ->
                    "Reboot"

        outcome =
            case model.step of
                Running action instance ->
                    [ Widget.loading Widget.Active (verb action ++ " " ++ instance.name ++ ": waiting for confirmation") ]

                Done action instance ->
                    [ Widget.notification Widget.Success (verb action ++ " " ++ instance.name) "EC2 accepted the request" ]

                Denied action instance why ->
                    [ Widget.notification Widget.Error (verb action ++ " " ++ instance.name ++ " was refused") why ]

                _ ->
                    []

        dialog =
            case model.step of
                Confirming action instance ->
                    [ Widget.dialog
                        { title = verb action ++ " " ++ instance.name
                        , open = Widget.On
                        , body = Widget.text (verb action ++ " instance " ++ instance.id ++ " (" ++ instance.kind ++ ", " ++ instance.zone ++ ").")
                        , confirm = verb action
                        , onConfirm = Confirm
                        , onClose = Dismiss
                        }
                    ]

                _ ->
                    []

        stateTag state =
            case state of
                "running" ->
                    Widget.status Bus.Done "running"

                "stopped" ->
                    Widget.status Bus.Stopped "stopped"

                "terminated" ->
                    Widget.status Bus.Failed "terminated"

                other ->
                    Widget.status Bus.Running other

        brief stamp =
            String.left 16 (String.replace "T" " " stamp)

        chart =
            case ( model.watched, model.points ) of
                ( Just metric, Answered points ) ->
                    Widget.chart Widget.LineChart (metric.namespace ++ " · " ++ metric.name) points

                ( Just _, Asking ) ->
                    Widget.skeleton 4

                ( Just metric, Refused why ) ->
                    Widget.notification Widget.Error ("No datapoints for " ++ metric.name) why

                ( Nothing, _ ) ->
                    Widget.muted "Pick an alarm to chart its metric."

        body account =
            Widget.column
                (outcome
                    ++ [ Widget.dashboard
                            [ Widget.metric "Instances running" (toFloat (List.length (List.filter (\one -> one.state == "running") account.instances)))
                            , Widget.tonedMetric Widget.Danger "Alarms firing" (toFloat (List.length (List.filter (\one -> one.state == "ALARM") account.alarms))) ""
                            , Widget.metric "Lambda functions" (toFloat (List.length account.functions))
                            , Widget.metric "S3 buckets" (toFloat (List.length account.buckets))
                            ]
                       , Widget.tabs
                            [ ( "EC2"
                              , Widget.table [ "Instance", "Type", "Zone", "Private IP", "State", "" ]
                                    (List.map
                                        (\instance ->
                                            [ Widget.column [ Widget.text instance.name, Widget.muted instance.id ]
                                            , Widget.muted instance.kind
                                            , Widget.muted instance.zone
                                            , Widget.muted instance.address
                                            , stateTag instance.state
                                            , case instance.state of
                                                "running" ->
                                                    Widget.menu [ ( "Reboot", Ask Reboot instance ), ( "Stop", Ask Stop instance ) ]

                                                "stopped" ->
                                                    Widget.button "Start" (Ask Start instance)

                                                _ ->
                                                    Widget.none
                                            ]
                                        )
                                        account.instances
                                    )
                              )
                            , ( "CloudWatch"
                              , Widget.column
                                    [ Widget.table [ "Alarm", "State", "Metric", "Reason", "Since", "" ]
                                        (List.map
                                            (\alarm ->
                                                [ Widget.text alarm.name
                                                , case alarm.state of
                                                    "ALARM" ->
                                                        Widget.tag Widget.Red "ALARM"

                                                    "OK" ->
                                                        Widget.tag Widget.Green "OK"

                                                    other ->
                                                        Widget.tag Widget.Gray other
                                                , Widget.muted (alarm.namespace ++ " · " ++ alarm.description)
                                                , Widget.muted alarm.reason
                                                , Widget.muted (brief alarm.since)
                                                , Widget.link "Chart" (Watch { namespace = alarm.namespace, name = alarm.metric })
                                                ]
                                            )
                                            account.alarms
                                        )
                                    , chart
                                    ]
                              )
                            , ( "Lambda"
                              , Widget.table [ "Function", "Runtime", "Memory", "Timeout", "Modified" ]
                                    (List.map
                                        (\function ->
                                            [ Widget.code function.name
                                            , Widget.text function.runtime
                                            , Widget.muted (String.fromInt function.memory ++ " MB")
                                            , Widget.muted (String.fromInt function.timeout ++ " s")
                                            , Widget.muted (brief function.modified)
                                            ]
                                        )
                                        account.functions
                                    )
                              )
                            , ( "S3"
                              , Widget.table [ "Bucket", "Created" ] (List.map (\bucket -> [ Widget.code bucket.name, Widget.muted (brief bucket.created) ]) account.buckets)
                              )
                            ]
                       ]
                )
    in
    Widget.screen "AWS"
        (Widget.page
            { title = "AWS"
            , subtitle =
                case model.account of
                    Answered account ->
                        "Account " ++ account.id ++ " · " ++ account.arn

                    _ ->
                        "EC2, CloudWatch, Lambda and S3"
            , actions = [ Widget.button "Refresh" Refresh ]
            , body =
                Widget.column
                    ((case model.account of
                        Asking ->
                            Widget.column [ Widget.loading Widget.Active "Running the inventory script (a live account asks for your consent)", Widget.skeleton 5 ]

                        Refused why ->
                            Widget.notification Widget.Error "The inventory script was refused" why

                        Answered account ->
                            body account
                     )
                        :: dialog
                    )
            }
        )
