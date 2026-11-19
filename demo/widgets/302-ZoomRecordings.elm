module ZoomRecordings exposing (main)

import Feed
import Json.Decode
import Json.Encode
import Live
import Widget
import Zoom


type alias Recording =
    { id : Int, topic : String, start : String, minutes : Int }


type alias Line =
    { at : String, speaker : String, text : String }


type alias Resource =
    { overview : String, nextSteps : List String, transcript : List Line, play : String }


{-| Which recording is open: the newest until the person picks one.
-}
type Choice
    = Newest
    | Picked Int


type alias Model =
    { recordings : Feed.Feed (List Recording), choice : Choice, resource : Feed.Feed Resource }


type Msg
    = GotRecordings Json.Decode.Value
    | GotResource Json.Decode.Value
    | Open Int


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { recordings = Feed.Waiting, choice = Newest, resource = Feed.Waiting }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    (Zoom.recordingsListFeed (Json.Encode.object []) GotRecordings
                        :: List.map
                            (\one -> Zoom.getRecordingResourceFeed (Json.Encode.object [ ( "meetingId", Json.Encode.string (String.fromInt one.id) ) ]) GotResource)
                            (List.filterMap identity [ opened model ])
                    )
        }


opened : Model -> Maybe Recording
opened model =
    case ( model.recordings, model.choice ) of
        ( Feed.Ready list, Newest ) ->
            List.head list

        ( Feed.Ready list, Picked id ) ->
            List.head (List.filter (\one -> one.id == id) list)

        _ ->
            Nothing


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotRecordings value ->
            ( { model
                | recordings =
                    Feed.decode
                        (Json.Decode.field "meetings"
                            (Json.Decode.list
                                (Json.Decode.map4 Recording
                                    (Json.Decode.field "id" Json.Decode.int)
                                    (Json.Decode.field "topic" Json.Decode.string)
                                    (Json.Decode.oneOf [ Json.Decode.field "start_time" Json.Decode.string, Json.Decode.succeed "" ])
                                    (Json.Decode.oneOf [ Json.Decode.field "duration" Json.Decode.int, Json.Decode.succeed 0 ])
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotResource value ->
            ( { model
                | resource =
                    Feed.decode
                        (Json.Decode.map4 Resource
                            (Json.Decode.oneOf [ Json.Decode.at [ "summary", "overview" ] Json.Decode.string, Json.Decode.succeed "" ])
                            (Json.Decode.oneOf [ Json.Decode.at [ "summary", "next_steps" ] (Json.Decode.list Json.Decode.string), Json.Decode.succeed [] ])
                            (Json.Decode.oneOf
                                [ Json.Decode.field "transcript"
                                    (Json.Decode.list
                                        (Json.Decode.map3 Line
                                            (Json.Decode.field "ts" Json.Decode.string)
                                            (Json.Decode.field "speaker" Json.Decode.string)
                                            (Json.Decode.field "text" Json.Decode.string)
                                        )
                                    )
                                , Json.Decode.succeed []
                                ]
                            )
                            (Json.Decode.oneOf [ Json.Decode.field "play_url" Json.Decode.string, Json.Decode.succeed "" ])
                        )
                        value
              }
            , Cmd.none
            )

        Open id ->
            ( { model | choice = Picked id, resource = Feed.Waiting }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        shown draw feed =
            case feed of
                Feed.Waiting ->
                    Widget.skeleton 4

                Feed.Ready data ->
                    draw data

                Feed.Refused error ->
                    Widget.notification Widget.Error "Zoom refused" (Json.Encode.encode 0 error)

                Feed.Garbled report ->
                    Widget.notification Widget.Error "Could not read Zoom's answer" report
    in
    Widget.panel "Zoom recordings"
        [ shown
            (\recordings ->
                case recordings of
                    [] ->
                        Widget.emptyState Widget.NoData "No recordings" "Recorded meetings show here with their summaries" []

                    _ ->
                        Widget.masterDetail
                            (Widget.structuredList []
                                (List.map
                                    (\one ->
                                        [ Widget.column
                                            [ Widget.link one.topic (Open one.id)
                                            , Widget.muted (String.replace "T" " " (String.left 16 one.start) ++ " · " ++ String.fromInt one.minutes ++ " min")
                                            ]
                                        ]
                                    )
                                    recordings
                                )
                            )
                            (Maybe.withDefault Widget.none
                                (Maybe.map
                                    (\one ->
                                        Widget.card one.topic
                                            (shown
                                                (\resource ->
                                                    Widget.column
                                                        [ Widget.label "Summary"
                                                        , Widget.text resource.overview
                                                        , Widget.label "Next steps"
                                                        , Widget.bullets (List.map Widget.text resource.nextSteps)
                                                        , Widget.label "Transcript"
                                                        , Widget.feed (List.map (\line -> { title = line.speaker, text = line.text, meta = line.at }) resource.transcript)
                                                        , if resource.play == "" then
                                                            Widget.none

                                                          else
                                                            Widget.externalLink "Play the recording" resource.play
                                                        ]
                                                )
                                                model.resource
                                            )
                                            []
                                    )
                                    (opened model)
                                )
                            )
            )
            model.recordings
        ]
