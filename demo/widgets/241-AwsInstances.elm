module AwsInstances exposing (main)

import Aws
import Bus
import Json.Decode
import Json.Encode
import Live
import Widget


type alias Instance =
    { id : String, name : String, kind : String, zone : String, state : String }


{-| What the DescribeInstances script has given so far.
-}
type Answer
    = Asking
    | Answered (List Instance)
    | Refused String


type Action
    = Start
    | Stop


type Step
    = Idle
    | Running Action Instance
    | Done Action Instance
    | Denied Action Instance String


type alias Model =
    { instances : Answer, step : Step }


type Msg
    = Got (Result String Json.Decode.Value)
    | Do Action Instance
    | Ran Action Instance (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { instances = Asking, step = Idle }, describe )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


run : String -> String -> String
run operation params =
    "result = await call_boto3(service_name=\"ec2\", operation_name=\"" ++ operation ++ "\", params=" ++ params ++ ")\nresult"


describe : Cmd Msg
describe =
    Live.attempt Got (Aws.awsRunScript (Json.Encode.object [ ( "code", Json.Encode.string (run "DescribeInstances" "{}") ) ]))


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Got (Ok value) ->
            let
                text path =
                    Json.Decode.oneOf [ Json.Decode.at path Json.Decode.string, Json.Decode.succeed "" ]

                instance =
                    Json.Decode.map5 Instance
                        (Json.Decode.field "InstanceId" Json.Decode.string)
                        (Json.Decode.oneOf
                            [ Json.Decode.field "Tags" (Json.Decode.list (Json.Decode.map2 Tuple.pair (Json.Decode.field "Key" Json.Decode.string) (Json.Decode.field "Value" Json.Decode.string)))
                                |> Json.Decode.map (\tags -> tags |> List.filter (\( key, _ ) -> key == "Name") |> List.map Tuple.second |> List.head |> Maybe.withDefault "")
                            , Json.Decode.succeed ""
                            ]
                        )
                        (text [ "InstanceType" ])
                        (text [ "Placement", "AvailabilityZone" ])
                        (text [ "State", "Name" ])
            in
            ( { model
                | instances =
                    Json.Decode.decodeValue
                        (Json.Decode.at [ "return_value", "Reservations" ] (Json.Decode.list (Json.Decode.field "Instances" (Json.Decode.list instance))) |> Json.Decode.map List.concat)
                        value
                        |> Result.map Answered
                        |> Result.withDefault (Refused "The instances did not fit")
              }
            , Cmd.none
            )

        Got (Err why) ->
            ( { model | instances = Refused why }, Cmd.none )

        Do action instance ->
            ( { model | step = Running action instance }
            , Live.attempt (Ran action instance)
                (Aws.awsRunScript
                    (Json.Encode.object
                        [ ( "code"
                          , Json.Encode.string
                                (run
                                    (case action of
                                        Start ->
                                            "StartInstances"

                                        Stop ->
                                            "StopInstances"
                                    )
                                    (Json.Encode.encode 0 (Json.Encode.object [ ( "InstanceIds", Json.Encode.list Json.Encode.string [ instance.id ] ) ]))
                                )
                          )
                        ]
                    )
                )
            )

        Ran action instance (Ok _) ->
            ( { model | step = Done action instance }, describe )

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

        outcome =
            case model.step of
                Idle ->
                    []

                Running action instance ->
                    [ Widget.loading Widget.Active (verb action ++ " " ++ instance.name ++ ": waiting for confirmation") ]

                Done action instance ->
                    [ Widget.notification Widget.Success (verb action ++ " " ++ instance.name) "EC2 accepted the request" ]

                Denied action instance why ->
                    [ Widget.notification Widget.Error (verb action ++ " " ++ instance.name ++ " was refused") why ]
    in
    Widget.panel "EC2 instances"
        (outcome
            ++ [ case model.instances of
                    Asking ->
                        Widget.skeleton 5

                    Refused why ->
                        Widget.notification Widget.Error "The DescribeInstances script was refused" why

                    Answered instances ->
                        Widget.table [ "Instance", "Type", "Zone", "State", "" ]
                            (List.map
                                (\instance ->
                                    [ Widget.column [ Widget.text instance.name, Widget.muted instance.id ]
                                    , Widget.muted instance.kind
                                    , Widget.muted instance.zone
                                    , case instance.state of
                                        "running" ->
                                            Widget.status Bus.Done "running"

                                        "stopped" ->
                                            Widget.status Bus.Stopped "stopped"

                                        other ->
                                            Widget.status Bus.Running other
                                    , case instance.state of
                                        "running" ->
                                            Widget.button "Stop" (Do Stop instance)

                                        "stopped" ->
                                            Widget.button "Start" (Do Start instance)

                                        _ ->
                                            Widget.none
                                    ]
                                )
                                instances
                            )
               ]
        )
