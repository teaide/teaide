module KubernetesPods exposing (main)

import Bus
import Feed
import Json.Decode
import Json.Encode
import Kubernetes
import Live
import Widget


type alias Pod =
    { name : String, ready : String, status : String, restarts : Int, age : String, node : String, namespace : String }


{-| A pod deletion the person asked for and how it ended.
-}
type Step
    = Idle
    | Deleting String
    | Deleted String
    | Denied String String


type alias Model =
    { pods : Feed.Feed (List Pod), step : Step }


type Msg
    = Got Json.Decode.Value
    | Delete Pod
    | Ran String (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { pods = Feed.Waiting, step = Idle }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Kubernetes.resourcesListFeed (Json.Encode.object [ ( "apiVersion", Json.Encode.string "v1" ), ( "kind", Json.Encode.string "Pod" ) ]) Got
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Got value ->
            let
                text key =
                    Json.Decode.oneOf [ Json.Decode.field key Json.Decode.string, Json.Decode.field key Json.Decode.int |> Json.Decode.map String.fromInt, Json.Decode.succeed "" ]

                pod =
                    Json.Decode.map7 Pod
                        (Json.Decode.field "Name" Json.Decode.string)
                        (text "Ready")
                        (text "Status")
                        (text "Restarts" |> Json.Decode.map (\shown -> String.words shown |> List.head |> Maybe.andThen String.toInt |> Maybe.withDefault 0))
                        (text "Age")
                        (text "Node")
                        (text "Namespace")
            in
            ( { model | pods = Feed.decode (Json.Decode.oneOf [ Json.Decode.field "items" (Json.Decode.list pod), Json.Decode.list pod ]) value }, Cmd.none )

        Delete pod ->
            ( { model | step = Deleting pod.name }
            , Live.attempt (Ran pod.name) (Kubernetes.podsDelete (Json.Encode.object [ ( "name", Json.Encode.string pod.name ), ( "namespace", Json.Encode.string pod.namespace ) ]))
            )

        Ran name (Ok _) ->
            ( { model | step = Deleted name }, Cmd.none )

        Ran name (Err why) ->
            ( { model | step = Denied name why }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        outcome =
            case model.step of
                Idle ->
                    []

                Deleting name ->
                    [ Widget.loading Widget.Active ("Deleting " ++ name ++ ": waiting for confirmation") ]

                Deleted name ->
                    [ Widget.notification Widget.Success ("Deleted " ++ name) "Its ReplicaSet starts a fresh pod" ]

                Denied name why ->
                    [ Widget.notification Widget.Error ("Deleting " ++ name ++ " was refused") why ]

        table pods =
            Widget.table [ "Pod", "Namespace", "Ready", "Status", "Restarts", "Age", "" ]
                (pods
                    |> List.sortBy (\pod -> negate pod.restarts)
                    |> List.map
                        (\pod ->
                            [ Widget.code pod.name
                            , Widget.muted pod.namespace
                            , Widget.text pod.ready
                            , if pod.status == "Running" then
                                Widget.status Bus.Done "Running"

                              else
                                Widget.status Bus.Failed pod.status
                            , if pod.restarts > 0 then
                                Widget.toned Widget.Danger (String.fromInt pod.restarts)

                              else
                                Widget.muted "0"
                            , Widget.muted pod.age
                            , Widget.tonedButton Widget.Danger "Delete" (Delete pod)
                            ]
                        )
                )
    in
    Widget.panel "Kubernetes pods"
        (outcome
            ++ [ case model.pods of
                    Feed.Waiting ->
                        Widget.skeleton 5

                    Feed.Ready pods ->
                        table pods

                    Feed.Refused error ->
                        Widget.notification Widget.Error "Kubernetes did not list pods" (Json.Encode.encode 0 error)

                    Feed.Garbled report ->
                        Widget.notification Widget.Error "Kubernetes's pods did not fit" report
               ]
        )
