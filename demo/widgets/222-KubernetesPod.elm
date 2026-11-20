module KubernetesPod exposing (main)

import Feed
import Json.Decode
import Json.Encode
import Kubernetes
import Live
import Widget


type alias Pod =
    { name : String, status : String, restarts : Int, namespace : String }


type alias Event =
    { kind : String, reason : String, object : String, message : String, time : String }


{-| Which pod the widget follows: the one restarting most, or one the person picked.
-}
type Focus
    = MostRestarts
    | Picked String


type alias Model =
    { pods : Feed.Feed (List Pod), focus : Focus, detail : Feed.Feed Json.Decode.Value, log : Feed.Feed String, events : Feed.Feed (List Event) }


type Msg
    = GotPods Json.Decode.Value
    | GotDetail Json.Decode.Value
    | GotLog Json.Decode.Value
    | GotEvents Json.Decode.Value
    | Pick String


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { pods = Feed.Waiting, focus = MostRestarts, detail = Feed.Waiting, log = Feed.Waiting, events = Feed.Waiting }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


chosen : Model -> Maybe Pod
chosen model =
    let
        pods =
            Feed.withDefault [] model.pods
    in
    case model.focus of
        Picked name ->
            List.head (List.filter (\pod -> pod.name == name) pods)

        MostRestarts ->
            List.head (List.sortBy (\pod -> negate pod.restarts) pods)


subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        (Kubernetes.resourcesListFeed (Json.Encode.object [ ( "apiVersion", Json.Encode.string "v1" ), ( "kind", Json.Encode.string "Pod" ) ]) GotPods
            :: (chosen model
                    |> Maybe.map
                        (\pod ->
                            let
                                named pairs =
                                    Json.Encode.object (( "name", Json.Encode.string pod.name ) :: ( "namespace", Json.Encode.string pod.namespace ) :: pairs)
                            in
                            [ Kubernetes.podsGetFeed (named []) GotDetail
                            , Kubernetes.podsLogFeed (named [ ( "tail", Json.Encode.int 50 ) ]) GotLog
                            , Kubernetes.eventsListFeed (Json.Encode.object [ ( "namespace", Json.Encode.string pod.namespace ) ]) GotEvents
                            ]
                        )
                    |> Maybe.withDefault []
               )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        text key =
            Json.Decode.oneOf [ Json.Decode.field key Json.Decode.string, Json.Decode.succeed "" ]

        items decoder =
            Json.Decode.oneOf [ Json.Decode.field "items" (Json.Decode.list decoder), Json.Decode.list decoder ]
    in
    case msg of
        GotPods value ->
            ( { model
                | pods =
                    Feed.decode
                        (items
                            (Json.Decode.map4 Pod
                                (Json.Decode.field "Name" Json.Decode.string)
                                (text "Status")
                                (Json.Decode.oneOf [ Json.Decode.field "Restarts" Json.Decode.int, text "Restarts" |> Json.Decode.map (\shown -> String.words shown |> List.head |> Maybe.andThen String.toInt |> Maybe.withDefault 0) ])
                                (text "Namespace")
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotDetail value ->
            ( { model | detail = Feed.decode Json.Decode.value value }, Cmd.none )

        GotLog value ->
            ( { model | log = Feed.decode Json.Decode.string value }, Cmd.none )

        GotEvents value ->
            ( { model | events = Feed.decode (items (Json.Decode.map5 Event (text "Type") (text "Reason") (text "InvolvedObject") (text "Message") (text "Timestamp"))) value }, Cmd.none )

        Pick name ->
            ( { model | focus = Picked name, detail = Feed.Waiting, log = Feed.Waiting }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    case chosen model of
        Nothing ->
            Widget.panel "Kubernetes pod" [ Widget.skeleton 5 ]

        Just pod ->
            let
                field path decoder =
                    case model.detail of
                        Feed.Ready value ->
                            Json.Decode.decodeValue (Json.Decode.at path decoder) value |> Result.toMaybe

                        _ ->
                            Nothing

                waiting =
                    field [ "status", "containerStatuses" ] (Json.Decode.index 0 (Json.Decode.at [ "state", "waiting", "reason" ] Json.Decode.string))

                lastExit =
                    field [ "status", "containerStatuses" ] (Json.Decode.index 0 (Json.Decode.at [ "lastState", "terminated", "exitCode" ] Json.Decode.int))
            in
            Widget.panel "Kubernetes pod"
                [ Widget.dropdown "Pod" (List.map .name (Feed.withDefault [] model.pods)) pod.name Pick
                , waiting
                    |> Maybe.map
                        (\reason ->
                            Widget.notification Widget.Error
                                reason
                                ("Restarted " ++ String.fromInt pod.restarts ++ " times" ++ (lastExit |> Maybe.map (\code -> ", last exit code " ++ String.fromInt code) |> Maybe.withDefault ""))
                        )
                    |> Maybe.withDefault Widget.none
                , Widget.keyValue
                    [ ( "Namespace", pod.namespace )
                    , ( "Status", pod.status )
                    , ( "Node", field [ "spec", "nodeName" ] Json.Decode.string |> Maybe.withDefault "" )
                    , ( "Image", field [ "spec", "containers" ] (Json.Decode.index 0 (Json.Decode.field "image" Json.Decode.string)) |> Maybe.withDefault "" )
                    ]
                , Widget.tabs
                    [ ( "Logs"
                      , case model.log of
                            Feed.Ready lines ->
                                Widget.code lines

                            Feed.Waiting ->
                                Widget.skeleton 4

                            Feed.Refused error ->
                                Widget.notification Widget.Error "No log" (Json.Encode.encode 0 error)

                            Feed.Garbled report ->
                                Widget.notification Widget.Error "The log did not fit" report
                      )
                    , ( "Events"
                      , Widget.table [ "Type", "Reason", "Message", "Time" ]
                            (Feed.withDefault [] model.events
                                |> List.filter (\event -> event.object == "Pod/" ++ pod.name)
                                |> List.map
                                    (\event ->
                                        [ if event.kind == "Warning" then
                                            Widget.tag Widget.Red "Warning"

                                          else
                                            Widget.tag Widget.Gray event.kind
                                        , Widget.text event.reason
                                        , Widget.text event.message
                                        , Widget.muted event.time
                                        ]
                                    )
                            )
                      )
                    ]
                ]
