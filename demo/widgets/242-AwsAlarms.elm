module AwsAlarms exposing (main)

import Aws
import Json.Decode
import Json.Encode
import Live
import Widget


type alias Alarm =
    { name : String, state : String, namespace : String, metric : String, description : String, since : String }


{-| What a script sent to aws___run_script has given so far.
-}
type Answer a
    = Asking
    | Answered a
    | Refused String


type alias Model =
    { alarms : Answer (List Alarm), points : Answer (List Widget.Point) }


type Msg
    = GotAlarms (Result String Json.Decode.Value)
    | GotPoints String (Result String Json.Decode.Value)
    | Chart Alarm


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { alarms = Asking, points = Asking }, run GotAlarms "DescribeAlarms" (Json.Encode.object []) )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


run : (Result String Json.Decode.Value -> Msg) -> String -> Json.Encode.Value -> Cmd Msg
run toMsg operation params =
    Live.attempt toMsg
        (Aws.awsRunScript
            (Json.Encode.object
                [ ( "code"
                  , Json.Encode.string
                        ("result = await call_boto3(service_name=\"cloudwatch\", operation_name=\"" ++ operation ++ "\", params=" ++ Json.Encode.encode 0 params ++ ")\nresult")
                  )
                ]
            )
        )


chart : Alarm -> Cmd Msg
chart alarm =
    run (GotPoints alarm.metric)
        "GetMetricStatistics"
        (Json.Encode.object
            [ ( "Namespace", Json.Encode.string alarm.namespace )
            , ( "MetricName", Json.Encode.string alarm.metric )
            , ( "Period", Json.Encode.int 600 )
            , ( "Statistics", Json.Encode.list Json.Encode.string [ "Average" ] )
            ]
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotAlarms (Ok value) ->
            let
                text key =
                    Json.Decode.oneOf [ Json.Decode.field key Json.Decode.string, Json.Decode.succeed "" ]
            in
            case
                Json.Decode.decodeValue
                    (Json.Decode.at [ "return_value", "MetricAlarms" ]
                        (Json.Decode.list
                            (Json.Decode.map6 Alarm (Json.Decode.field "AlarmName" Json.Decode.string) (text "StateValue") (text "Namespace") (text "MetricName") (text "AlarmDescription") (text "StateUpdatedTimestamp"))
                        )
                    )
                    value
            of
                Ok alarms ->
                    ( { model | alarms = Answered alarms }
                    , alarms |> List.filter (\alarm -> alarm.state == "ALARM") |> List.head |> Maybe.map chart |> Maybe.withDefault Cmd.none
                    )

                Err problem ->
                    ( { model | alarms = Refused (Json.Decode.errorToString problem) }, Cmd.none )

        GotAlarms (Err why) ->
            ( { model | alarms = Refused why }, Cmd.none )

        Chart alarm ->
            ( { model | points = Asking }, chart alarm )

        GotPoints metric (Ok value) ->
            ( { model
                | points =
                    Json.Decode.decodeValue
                        (Json.Decode.at [ "return_value", "Datapoints" ]
                            (Json.Decode.list
                                (Json.Decode.map2 (\stamp average -> { group = metric, key = String.slice 11 16 stamp, value = average })
                                    (Json.Decode.field "Timestamp" Json.Decode.string)
                                    (Json.Decode.field "Average" Json.Decode.float)
                                )
                            )
                        )
                        value
                        |> Result.map Answered
                        |> Result.withDefault (Refused "The datapoints did not fit")
              }
            , Cmd.none
            )

        GotPoints _ (Err why) ->
            ( { model | points = Refused why }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    Widget.panel "CloudWatch alarms"
        (case model.alarms of
            Asking ->
                [ Widget.skeleton 5 ]

            Refused why ->
                [ Widget.notification Widget.Error "The DescribeAlarms script was refused" why ]

            Answered alarms ->
                [ Widget.table [ "Alarm", "State", "Metric", "Since", "" ]
                    (List.map
                        (\alarm ->
                            [ Widget.text alarm.name
                            , if alarm.state == "ALARM" then
                                Widget.tag Widget.Red "ALARM"

                              else
                                Widget.tag Widget.Gray alarm.state
                            , Widget.muted (alarm.namespace ++ " · " ++ alarm.description)
                            , Widget.muted (String.slice 11 16 alarm.since)
                            , Widget.link "Chart" (Chart alarm)
                            ]
                        )
                        alarms
                    )
                , case model.points of
                    Answered points ->
                        Widget.chart Widget.LineChart (points |> List.head |> Maybe.map .group |> Maybe.withDefault "Metric") points

                    Asking ->
                        Widget.skeleton 3

                    Refused why ->
                        Widget.notification Widget.Error "No datapoints" why
                ]
        )
