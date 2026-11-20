module KubernetesWorkloads exposing (main)

import Feed
import Json.Decode
import Json.Encode
import Kubernetes
import Live
import Widget


type alias Workload =
    { name : String, namespace : String, ready : String, wanted : Int, available : Int, age : String }


{-| The last scale asked for and how it ended.
-}
type Step
    = Idle
    | Scaling String Int
    | Scaled String Int
    | Denied String String


type alias Model =
    { workloads : Feed.Feed (List Workload), step : Step }


type Msg
    = Got Json.Decode.Value
    | Scale Workload Int
    | Ran String Int (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { workloads = Feed.Waiting, step = Idle }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Kubernetes.resourcesListFeed (Json.Encode.object [ ( "apiVersion", Json.Encode.string "apps/v1" ), ( "kind", Json.Encode.string "Deployment" ) ]) Got
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Got value ->
            let
                text key =
                    Json.Decode.oneOf [ Json.Decode.field key Json.Decode.string, Json.Decode.field key Json.Decode.int |> Json.Decode.map String.fromInt, Json.Decode.succeed "" ]

                count key =
                    text key |> Json.Decode.map (\shown -> String.toInt shown |> Maybe.withDefault 0)

                workload =
                    Json.Decode.map6 Workload (Json.Decode.field "Name" Json.Decode.string) (text "Namespace") (text "Ready") (count "Up-to-date") (count "Available") (text "Age")
            in
            ( { model | workloads = Feed.decode (Json.Decode.oneOf [ Json.Decode.field "items" (Json.Decode.list workload), Json.Decode.list workload ]) value }, Cmd.none )

        Scale workload replicas ->
            ( { model | step = Scaling workload.name replicas }
            , Live.attempt (Ran workload.name replicas)
                (Kubernetes.resourcesScale
                    (Json.Encode.object
                        [ ( "apiVersion", Json.Encode.string "apps/v1" )
                        , ( "kind", Json.Encode.string "Deployment" )
                        , ( "name", Json.Encode.string workload.name )
                        , ( "namespace", Json.Encode.string workload.namespace )
                        , ( "scale", Json.Encode.int replicas )
                        ]
                    )
                )
            )

        Ran name replicas (Ok _) ->
            ( { model | step = Scaled name replicas }, Cmd.none )

        Ran name _ (Err why) ->
            ( { model | step = Denied name why }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        outcome =
            case model.step of
                Idle ->
                    []

                Scaling name replicas ->
                    [ Widget.loading Widget.Active ("Scaling " ++ name ++ " to " ++ String.fromInt replicas ++ ": waiting for confirmation") ]

                Scaled name replicas ->
                    [ Widget.notification Widget.Success ("Scaled " ++ name) (String.fromInt replicas ++ " replicas") ]

                Denied name why ->
                    [ Widget.notification Widget.Error ("Scaling " ++ name ++ " was refused") why ]
    in
    Widget.panel "Kubernetes workloads"
        (outcome
            ++ [ case model.workloads of
                    Feed.Waiting ->
                        Widget.skeleton 5

                    Feed.Ready workloads ->
                        Widget.table [ "Deployment", "Namespace", "Ready", "Age", "Replicas" ]
                            (List.map
                                (\workload ->
                                    [ Widget.code workload.name
                                    , Widget.muted workload.namespace
                                    , if workload.available < workload.wanted then
                                        Widget.toned Widget.Danger workload.ready

                                      else
                                        Widget.text workload.ready
                                    , Widget.muted workload.age
                                    , Widget.line
                                        [ Widget.button "−" (Scale workload (max 0 (workload.wanted - 1)))
                                        , Widget.text (String.fromInt workload.wanted)
                                        , Widget.button "+" (Scale workload (workload.wanted + 1))
                                        ]
                                    ]
                                )
                                workloads
                            )

                    Feed.Refused error ->
                        Widget.notification Widget.Error "Kubernetes did not list deployments" (Json.Encode.encode 0 error)

                    Feed.Garbled report ->
                        Widget.notification Widget.Error "Kubernetes's deployments did not fit" report
               ]
        )
