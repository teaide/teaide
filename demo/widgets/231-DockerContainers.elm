module DockerContainers exposing (main)

import Bus
import Docker
import Feed
import Json.Decode
import Json.Encode
import Live
import Widget


{-| Whether a container runs; one that ended keeps its exit code.
-}
type Power
    = Up
    | Exited Int
    | Other String


type alias Container =
    { id : String, name : String, image : String, power : Power }


type Action
    = Start
    | Stop


type Step
    = Idle
    | Running Action String
    | Done Action String
    | Denied Action String String


type alias Model =
    { containers : Feed.Feed (List Container), step : Step }


type Msg
    = Got Json.Decode.Value
    | Do Action Container
    | Ran Action String (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { containers = Feed.Waiting, step = Idle }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Docker.listContainersFeed (Json.Encode.object [ ( "all", Json.Encode.bool True ) ]) Got
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Got value ->
            let
                container =
                    Json.Decode.map4 Container
                        (Json.Decode.oneOf [ Json.Decode.field "short_id" Json.Decode.string, Json.Decode.field "id" Json.Decode.string ])
                        (Json.Decode.field "name" Json.Decode.string)
                        (Json.Decode.oneOf [ Json.Decode.at [ "config", "image" ] Json.Decode.string, Json.Decode.succeed "" ])
                        (Json.Decode.map2
                            (\status code ->
                                case status of
                                    "running" ->
                                        Up

                                    "exited" ->
                                        Exited code

                                    other ->
                                        Other other
                            )
                            (Json.Decode.field "status" Json.Decode.string)
                            (Json.Decode.oneOf [ Json.Decode.at [ "state", "ExitCode" ] Json.Decode.int, Json.Decode.succeed 0 ])
                        )
            in
            ( { model | containers = Feed.decode (Json.Decode.oneOf [ Json.Decode.field "result" (Json.Decode.list container), Json.Decode.list container ]) value }, Cmd.none )

        Do action container ->
            let
                target =
                    Json.Encode.object [ ( "container_id", Json.Encode.string container.id ) ]
            in
            ( { model | step = Running action container.name }
            , Live.attempt (Ran action container.name)
                (case action of
                    Start ->
                        Docker.startContainer target

                    Stop ->
                        Docker.stopContainer target
                )
            )

        Ran action name (Ok _) ->
            ( { model | step = Done action name }, Cmd.none )

        Ran action name (Err why) ->
            ( { model | step = Denied action name why }, Cmd.none )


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

                Running action name ->
                    [ Widget.loading Widget.Active (verb action ++ " " ++ name ++ ": waiting for confirmation") ]

                Done action name ->
                    [ Widget.notification Widget.Success (verb action ++ " " ++ name) "Docker did it" ]

                Denied action name why ->
                    [ Widget.notification Widget.Error (verb action ++ " " ++ name ++ " was refused") why ]
    in
    Widget.panel "Docker containers"
        (outcome
            ++ [ case model.containers of
                    Feed.Waiting ->
                        Widget.skeleton 5

                    Feed.Ready containers ->
                        Widget.table [ "Name", "Image", "Status", "" ]
                            (List.map
                                (\container ->
                                    [ Widget.text container.name
                                    , Widget.code container.image
                                    , case container.power of
                                        Up ->
                                            Widget.status Bus.Done "running"

                                        Exited 0 ->
                                            Widget.status Bus.Stopped "exited (0)"

                                        Exited code ->
                                            Widget.status Bus.Failed ("exited (" ++ String.fromInt code ++ ")")

                                        Other status ->
                                            Widget.status Bus.Queued status
                                    , case container.power of
                                        Up ->
                                            Widget.button "Stop" (Do Stop container)

                                        _ ->
                                            Widget.button "Start" (Do Start container)
                                    ]
                                )
                                containers
                            )

                    Feed.Refused error ->
                        Widget.notification Widget.Error "Docker did not list containers" (Json.Encode.encode 0 error)

                    Feed.Garbled report ->
                        Widget.notification Widget.Error "Docker's containers did not fit" report
               ]
        )
