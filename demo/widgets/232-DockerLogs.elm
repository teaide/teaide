module DockerLogs exposing (main)

import Docker
import Feed
import Json.Decode
import Json.Encode
import Live
import Widget


type alias Container =
    { name : String, status : String, exitCode : Int }


{-| Whose log is shown: the container that failed, or one the person picked.
-}
type Focus
    = Failed
    | Picked String


type alias Model =
    { containers : Feed.Feed (List Container), focus : Focus, logs : Feed.Feed (List String) }


type Msg
    = GotContainers Json.Decode.Value
    | GotLogs Json.Decode.Value
    | Pick String


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { containers = Feed.Waiting, focus = Failed, logs = Feed.Waiting }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    (Docker.listContainersFeed (Json.Encode.object [ ( "all", Json.Encode.bool True ) ]) GotContainers
                        :: (chosen model
                                |> Maybe.map (\name -> [ Docker.fetchContainerLogsFeed (Json.Encode.object [ ( "container_id", Json.Encode.string name ), ( "tail", Json.Encode.int 100 ) ]) GotLogs ])
                                |> Maybe.withDefault []
                           )
                    )
        }


chosen : Model -> Maybe String
chosen model =
    let
        containers =
            Feed.withDefault [] model.containers
    in
    case model.focus of
        Picked name ->
            Just name

        Failed ->
            List.filter (\container -> container.exitCode /= 0) containers
                ++ containers
                |> List.head
                |> Maybe.map .name


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotContainers value ->
            let
                container =
                    Json.Decode.map3 Container
                        (Json.Decode.field "name" Json.Decode.string)
                        (Json.Decode.field "status" Json.Decode.string)
                        (Json.Decode.oneOf [ Json.Decode.at [ "state", "ExitCode" ] Json.Decode.int, Json.Decode.succeed 0 ])
            in
            ( { model | containers = Feed.decode (Json.Decode.oneOf [ Json.Decode.field "result" (Json.Decode.list container), Json.Decode.list container ]) value }, Cmd.none )

        GotLogs value ->
            ( { model | logs = Feed.decode (Json.Decode.field "logs" (Json.Decode.list Json.Decode.string)) value }, Cmd.none )

        Pick name ->
            ( { model | focus = Picked name, logs = Feed.Waiting }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    Widget.panel "Docker logs"
        (case chosen model of
            Nothing ->
                [ Widget.skeleton 5 ]

            Just name ->
                [ Widget.dropdown "Container" (List.map .name (Feed.withDefault [] model.containers)) name Pick
                , Feed.withDefault [] model.containers
                    |> List.filter (\container -> container.name == name && container.exitCode /= 0)
                    |> List.head
                    |> Maybe.map (\container -> Widget.notification Widget.Error (name ++ " " ++ container.status) ("Exit code " ++ String.fromInt container.exitCode))
                    |> Maybe.withDefault Widget.none
                , case model.logs of
                    Feed.Ready lines ->
                        Widget.code (String.join "\n" lines)

                    Feed.Waiting ->
                        Widget.skeleton 5

                    Feed.Refused error ->
                        Widget.notification Widget.Error "No logs" (Json.Encode.encode 0 error)

                    Feed.Garbled report ->
                        Widget.notification Widget.Error "The logs did not fit" report
                ]
        )
